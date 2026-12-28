class JrcCampaigns::SequenceReply
  STOP = /\A(?:parar promocoes|parar|sair|cancelar promocoes|stop|nao quero (?:mais receber|receber mais)(?: promocoes| mensagens)?)\z/

  def self.normalize(value)
    I18n.transliterate(value.to_s).downcase.gsub(/[[:punct:]]/, ' ').squish
  end

  def initialize(message, payload)
    @message = message
    @payload = payload
  end

  def perform
    return unless incoming?

    text = normalized_text
    stop = STOP.match?(text)
    return offer_question unless stop || text == 'quero ser avisado'

    return unless account.feature_enabled?('jrc_campaigns')

    handle_reply(stop)
  end

  private

  attr_reader :message, :payload

  delegate :account, to: :message

  def handle_reply(stop)
    return true if stop && stop_test_delivery

    recipient = origin(sender_phones, stop)
    track(recipient, recipient.phone_number, stop) if recipient
  end

  def incoming?
    message&.persisted? && message.incoming?
  end

  def offer_question
    return unless payload[:type] == 'text'
    return unless account.custom_attributes['nico_enabled'] == true && account.feature_enabled?('jrc_campaigns')
    return unless message.inbox.channel.try(:provider) == 'whatsapp_cloud' && sender_phones.present?

    route_question(sender_phones)
    nil
  rescue StandardError => e
    Rails.logger.error("NICO campaign routing failed message=#{message.id} error=#{e.class}")
    nil
  end

  def route_question(phones)
    reference = payload.dig(:context, :id)
    recipient = origin(phones, false) if reference.present?
    JrcNico::OfferContext.enqueue(message, recipient, phones, reference)
  end

  def normalized_text
    self.class.normalize(payload.dig(:button, :text) || payload.dig(:interactive, :button_reply, :title) || payload.dig(:text, :body))
  end

  def sender_phones
    phone = JrcCampaigns::PhoneNormalizer.call(payload[:from])
    numbers = JrcCampaigns::Response.phone_forms(phone)
    source = JrcCampaigns::PhoneNormalizer.call(message.conversation.contact_inbox.source_id)
    numbers.include?(source) ? numbers : []
  end

  def track(recipient, phone, stop)
    if stop && !recipient.campaign.sequence_stage?
      record_individual_stop(phone, campaign_stop_id: recipient.campaign_id)
      return mark_reply(recipient)
    end

    meta = recipient.campaign.metadata
    sequence = JrcCampaigns::Sequence.find_by!(account: account, id: meta.fetch('sequence_id'))
    index = meta.fetch('offer_index')
    return unless stop || meta['phase'] == 'invite'

    account.with_lock do
      record(sequence, recipient, index, phone, stop)
    end
    mark_reply(recipient)
  end

  def mark_reply(recipient)
    JrcCampaigns::ReplyTrackerService.call(
      contact: message.conversation.contact, inbox: message.inbox, conversation: message.conversation, exact_recipient: recipient
    )
    true
  end

  def stop_test_delivery
    reference = payload.dig(:context, :id)
    return false if reference.blank?

    test = JrcCampaigns::TestDelivery.find_by(account: account, inbox: message.inbox, external_id: reference, phone_number: sender_phones)
    return false unless test

    record_individual_stop(test.phone_number, campaign_test_stop_id: test.id)
    true
  end

  def record_individual_stop(phone, attributes)
    account.with_lock do
      forms = JrcCampaigns::Response.phone_forms(phone)
      protected_entries = account.jrc_campaign_blacklists.where(source: JrcCampaigns::MarketingRefusal::PROTECTED)
      next if protected_entries.exists?(phone_number: forms) || JrcCampaigns::Response.stopped?(account, phone)

      reply = withdraw(phone, 'campaign')
      message.conversation.messages.create!(account: account, inbox: message.inbox, message_type: :outgoing, content: reply,
                                            additional_attributes: attributes)
    end
  end

  def origin(phone, stop)
    campaigns = account.jrc_campaigns.where(delivery_channel: 'whatsapp')
    campaigns = campaigns.where("metadata ->> 'sequence_id' IS NOT NULL") unless stop
    scope = JrcCampaigns::Recipient.where(inbox: message.inbox, phone_number: phone, campaign: campaigns)
    reference = payload.dig(:context, :id)
    if reference.present?
      delivery = JrcCampaigns::Delivery.where(inbox: message.inbox, recipient: scope, external_id: reference).where.not(sent_at: nil).first
      return delivery.recipient if delivery
    end
    scope.where.not(sent_at: nil).order(sent_at: :desc).first if stop
  end

  def record(sequence, recipient, index, phone, stop)
    return if JrcCampaigns::Response.stopped?(account, phone)

    reply = stop ? withdraw(phone) : register(sequence, index, phone)
    return unless reply

    sequence.responses.create!(account: account, offer_index: index, campaign_id: recipient.campaign_id, phone: phone,
                               message_id: message.id, kind: stop ? 'stop' : 'interest')
    attributes = { sequence_id: sequence.id }
    unless stop
      attributes[:campaign_interest_id] = recipient.id
      attributes[:offer_owner] = message.conversation.assignee_id
    end
    message.conversation.messages.create!(account: account, inbox: message.inbox, message_type: :outgoing, content: reply,
                                          additional_attributes: attributes)
  end

  def withdraw(phone, source = 'sequence')
    JrcCampaigns::MarketingRefusal.record(account, phone, source: source, reason: 'Parar promoções')
    'Tudo certo! Você saiu da lista de promoções da GoPure.'
  end

  def register(sequence, index, phone)
    return if sequence.responses.exists?(offer_index: index, phone: phone, kind: 'interest')
    return if JrcCampaigns::EligibilityPolicy.new(account: account, phone_number: phone).rejection_reason

    opening = sequence.campaigns.find_by!("metadata ->> 'offer_index' = ? AND metadata ->> 'phase' = 'open'", index.to_s)
    return if opening.scheduled_at <= Time.current || opening.canceled?

    offer = sequence.offers.fetch(index)
    date = Date.iso8601(offer.fetch('date')).strftime('%d/%m')
    "Interesse registrado! 💚 #{offer['product']} em #{date}, às #{offer['start']} (Brasília). #{sequence.settings['benefit']}".strip
  end
end
