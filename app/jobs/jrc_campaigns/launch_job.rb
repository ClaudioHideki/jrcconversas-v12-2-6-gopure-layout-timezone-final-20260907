class JrcCampaigns::LaunchJob < ApplicationJob
  queue_as :low

  def perform(campaign_id, scheduled_for = nil)
    campaign = JrcCampaigns::Campaign.find_by(id: campaign_id)
    return unless campaign
    return if campaign.status.in?(%w[canceled paused completed])
    return if stale_schedule?(campaign, scheduled_for)

    if campaign.scheduled? && campaign.scheduled_at&.future?
      self.class.set(wait_until: campaign.scheduled_at).perform_later(campaign.id, campaign.scheduled_at.to_i)
      return
    end

    return if campaign.draft?

    JrcCampaigns::LaunchService.new(campaign).perform(expected_at: scheduled_for)
  rescue ActiveRecord::RecordInvalid, JrcCampaigns::ScheduleGuard::Closed
    # Human action is required. LaunchFailure recorded the reason under the campaign lock.
    nil
  end

  private

  def stale_schedule?(campaign, scheduled_for)
    return false if scheduled_for.blank?

    !campaign.scheduled? || campaign.scheduled_at.to_i != scheduled_for.to_i
  end
end
