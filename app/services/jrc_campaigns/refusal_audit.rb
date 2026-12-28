class JrcCampaigns::RefusalAudit
  def initialize(account)
    @account = account
  end

  def preview
    blocked = @account.jrc_campaign_blacklists.pluck(:phone_number).to_set
    @missing = history.reject do |phone, at|
      forms = JrcCampaigns::Response.phone_forms(phone)
      forms.any? { |item| blocked.include?(item) } || reauthorized?(forms, at)
    end
    { account: @account.id, historical: history.size, missing: @missing.size, endings: @missing.keys.map { |phone| phone.last(4) },
      digest: Digest::SHA256.hexdigest([@account.id, @missing.sort].to_json) }
  end

  def apply!(digest)
    @account.with_lock do
      @history = nil
      report = preview
      raise ArgumentError, 'Simulação desatualizada.' unless report[:digest] == digest

      @missing.each_key { |phone| JrcCampaigns::MarketingRefusal.record(@account, phone) }
      report
    end
  end

  private

  def reauthorized?(forms, at)
    JrcCampaigns::Consent.active.where(account: @account, phone_number: forms, purpose: 'whatsapp_campaigns')
                         .exists?(['granted_at > ? AND evidence LIKE ?', at, 'Reautorização verificada:%'])
  end

  def history
    @history ||= begin
      rows = {}
      JrcCampaigns::Response.stops(@account).pluck(:phone, :created_at).each { |phone, at| add(rows, phone, at) }
      recipients = JrcCampaigns::Recipient.where(campaign: @account.jrc_campaigns.where(delivery_channel: 'whatsapp'))
      recipients.includes(:deliveries).find_each do |row|
        add(rows, row.phone_number, row.failed_at || row.created_at) if refusal?(row)
      end
      add_events(rows)
      rows
    end
  end

  def add_events(rows)
    inboxes = @account.inboxes.where(channel_type: 'Channel::Whatsapp')
    JrcCampaigns::StatusEvent.where(inbox: inboxes, status: 'failed').find_each do |event|
      next unless JrcCampaigns::MarketingRefusal.error(event.provider_errors)

      link = { inbox_id: event.inbox_id, external_id: event.external_id }
      recipient = JrcCampaigns::Delivery.find_by(link)&.recipient
      add(rows, recipient.phone_number, event.occurred_at) if recipient && recipient.campaign.account_id == @account.id
      test = JrcCampaigns::TestDelivery.find_by(link.merge(account: @account))
      add(rows, test.phone_number, event.occurred_at) if test
    end
  end

  def refusal?(row)
    JrcCampaigns::MarketingRefusal.explicit?(row.metadata['meta_error_code'], row.error_message) ||
      row.deliveries.any? { |delivery| JrcCampaigns::MarketingRefusal.explicit?(nil, delivery.error_message) }
  end

  def add(rows, phone, at)
    key = JrcCampaigns::Response.phone_forms(phone).last
    rows[key] = [rows[key], at].compact.max if key
  end
end
