class JrcCampaigns::MarketingRefusal
  TEXT = /chosen[ ]to[ ]stop[ ]receiving[ ]marketing|opted[ ]out[ ]of[ ](?:receiving[ ])?marketing|
          cancelou[ ]o[ ]recebimento[ ]de[ ]mensagens[ ]de[ ]marketing|recusa[ ]de[ ]marketing[ ]na[ ]Meta/ix
  PROTECTED = %w[meta campaign sequence].freeze

  def self.explicit?(code, text)
    return code.to_s == '131050' if code.present?

    text.to_s.match?(/\A(?:\(#|#)?131050\b/) || TEXT.match?(text.to_s)
  end

  def self.reauthorize!(entry, admin, message_id)
    account = entry.account
    account.with_lock do
      entry.reload
      raise ArgumentError unless account.account_users.exists?(user_id: admin.id, role: :administrator)
      raise ArgumentError unless entry.source.in?(%w[meta campaign]) && !JrcCampaigns::Response.stopped?(account, entry.phone_number)

      message = Message.where(account: account, private: false, message_type: :incoming, sender_type: 'Contact').find(message_id)
      verify_evidence!(entry, message)
      JrcCampaigns::Consent.create!(account: account, recorded_by: admin, phone_number: entry.phone_number, purpose: 'whatsapp_campaigns',
                                    granted_at: message.created_at,
                                    evidence: "Reautorização verificada: WhatsApp ##{message.id}, bloqueio ##{entry.id}")
      entry.destroy!
    end
  end

  def self.verify_evidence!(entry, message)
    raise ArgumentError unless message.created_at > entry.updated_at && message.created_at <= Time.current
    raise ArgumentError unless message.inbox.channel_type == 'Channel::Whatsapp' && message.source_id.present?
    raise ArgumentError unless message.content.to_s.strip.casecmp?('Autorizo receber promoções novamente pelo WhatsApp')

    verify_sender!(entry, message)
  end

  def self.verify_sender!(entry, message)
    forms = JrcCampaigns::Response.phone_forms(entry.phone_number)
    raise ArgumentError unless forms.include?(message.sender.phone_number) && message.sender.account_id == entry.account_id
    raise ArgumentError unless forms.include?(JrcCampaigns::PhoneNormalizer.call(message.conversation.contact_inbox.source_id))
  end

  def self.record(account, phone, source: 'meta', reason: 'Recusa de marketing na Meta')
    return unless phone.to_s.match?(/\A\+?\d+\z/)

    number = JrcCampaigns::PhoneNormalizer.call(phone)
    return unless number.match?(/\A\+[1-9]\d{7,14}\z/)

    forms = JrcCampaigns::Response.phone_forms(number)
    account.with_lock do
      entry = account.jrc_campaign_blacklists.find_by(phone_number: forms)
      if entry
        entry.update!(source: source, reason: reason) unless PROTECTED.include?(entry.source)
      else
        entry = account.jrc_campaign_blacklists.create!(phone_number: number, source: source, reason: reason)
      end
      JrcCampaigns::Consent.where(account: account, phone_number: forms, revoked_at: nil).find_each do |consent|
        consent.update!(revoked_at: Time.current)
      end
      entry
    end
  end

  def self.preferences(account, value)
    Array.wrap(value[:user_preferences]).each do |item|
      next unless item[:category].to_s.casecmp?('marketing') && item[:value].to_s.casecmp?('stop')

      record(account, preference_phone(item, Array.wrap(value[:contacts])))
    end
  end

  def self.preference_phone(item, contacts)
    item[:wa_id] || item[:from] || preference_contact(item, contacts)&.dig(:wa_id)
  end

  def self.preference_contact(item, contacts)
    contact = contacts.find { |row| item[:user_id].present? && row[:user_id] == item[:user_id] }
    contact ||= contacts.first if contacts.one? && item[:user_id].blank?
    contact
  end

  def self.error_fields(errors)
    Array.wrap(errors).filter_map { |raw| raw.to_h.with_indifferent_access if raw.respond_to?(:to_h) }
  end

  def self.error(errors)
    error_fields(errors).find do |item|
      details = item[:error_data][:details] if item[:error_data].is_a?(Hash)
      explicit?(item[:code], [item[:title], item[:message], details].join(' ').strip)
    end
  end
end
