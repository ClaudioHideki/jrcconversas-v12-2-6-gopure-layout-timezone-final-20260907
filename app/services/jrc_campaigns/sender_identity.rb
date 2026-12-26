class JrcCampaigns::SenderIdentity
  def initialize(campaign)
    @campaign = campaign
  end

  def signature
    @campaign.sending_inbox_links.filter_map do |link|
      inbox = link.inbox
      next unless inbox.channel_type == 'Channel::Whatsapp'

      channel = inbox.channel
      settings = channel.provider_config.to_h.slice('phone_number_id', 'business_account_id', 'waba_id')
      [inbox.id, channel.id, channel.provider, channel.phone_number, settings, media(inbox)]
    end
  end

  private

  def media(inbox)
    @campaign.steps.order(:position, :id).filter_map do |step|
      next unless step.kind == 'template'

      data = step.attributes.merge(step.inbox_overrides.to_h[inbox.id.to_s].to_h)
      id = data.dig('template_params', 'processed_params', 'header', 'media_asset_id') || data['media_asset_id']
      next unless id

      blob = @campaign.account.jrc_campaign_media_assets.find(id).file.blob
      [id, blob.id, blob.checksum]
    end
  end
end
