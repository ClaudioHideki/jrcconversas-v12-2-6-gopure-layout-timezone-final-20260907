class JrcCampaigns::MediaGuard
  class Unavailable < ArgumentError; end

  def self.check!(campaign)
    return unless campaign.whatsapp?

    campaign.sending_inbox_links.each do |link|
      campaign.steps.where(kind: 'template').find_each { |step| check_step!(campaign, link, step) }
    end
  end

  def self.check_step!(campaign, link, step)
    config = step.attributes.merge(step.inbox_overrides.to_h[link.inbox.id.to_s].to_h)
    header = config['template_params'].to_h.dig('processed_params', 'header')
    return unless header.is_a?(Hash) && JrcCampaigns::TemplateConfiguration::MEDIA_TYPES.include?(header['media_type'])

    fetch!(campaign.account, header['media_asset_id'] || config['media_asset_id'])
  end

  def self.fetch!(account, id)
    asset = account.jrc_campaign_media_assets.find(id)
    JrcCampaigns::MetaMedia.validate!(asset)
    asset
  rescue StandardError => e
    Rails.logger.warn("[campaign_media] account=#{account.id} asset=#{id.to_i} error=#{e.class}")
    reason = e.is_a?(ArgumentError) ? e.message : 'Arquivo indisponível no armazenamento.'
    raise Unavailable, "Mídia ##{id.to_i}. #{reason} Confira o arquivo e o armazenamento compartilhado entre Rails e Sidekiq antes de retomar."
  end

  def self.pause!(campaign, delivery, recipient, message)
    campaign.with_lock do
      next if campaign.canceled?

      delivery.update!(status: 'queued', error_message: message)
      recipient.update!(status: 'queued', metadata: recipient.metadata.merge('pending_step_id' => delivery.step_id))
      next unless campaign.running?

      campaign.update!(status: 'paused', paused_at: Time.current, last_error: message)
      campaign.events.create!(event_type: 'monitor_alert', occurred_at: Time.current, payload: { reason: message })
    end
  end
end
