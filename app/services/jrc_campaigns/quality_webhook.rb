class JrcCampaigns::QualityWebhook
  FIELDS = %w[phone_number_quality_update message_template_quality_update message_template_status_update business_capability_update].freeze

  # Only a refresh signal. Never trust scores, limits or URLs in the webhook.
  def self.handle(params)
    params = params.with_indifferent_access if params.is_a?(Hash)
    return false unless params[:object] == 'whatsapp_business_account' && FIELDS.include?(params.dig(:entry, 0, :changes, 0, :field))

    waba = params.dig(:entry, 0, :id).to_s
    return true unless waba.match?(/^[0-9]+$/)

    accounts = Channel::Whatsapp.where(provider: 'whatsapp_cloud').where("provider_config->>'business_account_id' = ?", waba).select(:account_id)
    JrcCampaigns::HealthProfile.where(account_id: accounts).where("settings->>'monitor' = 'true'").find_each do |profile|
      JrcCampaigns::QualityJob.perform_later(profile.id)
    end
    true
  end
end
