class JrcCampaigns::QualityJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform(profile_id = nil)
    profiles = JrcCampaigns::HealthProfile.where("settings->>'monitor' = 'true'")
    profiles = profiles.where(id: profile_id) if profile_id
    profiles.find_each do |profile|
      next unless profile.account.feature_enabled?('jrc_campaigns')

      monitor = JrcCampaigns::QualityMonitor.new(profile)
      profile_id ? monitor.refresh : monitor.refresh(periodic: true)
    rescue StandardError => e
      Rails.logger.warn("Campaign quality profile=#{profile.id} error=#{e.class}")
    end
  end
end
