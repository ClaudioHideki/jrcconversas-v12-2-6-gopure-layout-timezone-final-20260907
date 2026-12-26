class JrcCampaigns::RecoveryJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    connection = ActiveRecord::Base.connection
    return unless connection.select_value('SELECT pg_try_advisory_lock(628749220)')

    begin
      @jobs = nil
      JrcCampaigns::Campaign.where(status: %w[scheduled running]).find_each { |campaign| inspect_campaign(campaign) }
    ensure
      connection.select_value('SELECT pg_advisory_unlock(628749220)')
    end
  end

  private

  def inspect_campaign(campaign)
    return unless campaign.account.feature_enabled?('jrc_campaigns')
    return check_schedule(campaign) if campaign.scheduled?
    return repair_launch(campaign, nil) unless campaign.latest_execution&.running?

    execution = campaign.latest_execution
    health = JrcCampaigns::Progress.for(execution)
    if health[:uncertain].positive? || execution.recipients.where(status: 'processing', updated_at: ..10.minutes.ago).exists?
      issue(campaign, 'Envio sem confirmação. Confira o provedor antes de qualquer reenvio.')
    elsif health[:pending].zero?
      return JrcCampaigns::ExecutionCompletionService.new(execution).check!
    end
    JrcCampaigns::Recovery.new(campaign, jobs).perform
  rescue StandardError => e
    Rails.logger.warn("Campaign monitor id=#{campaign.id} error=#{e.class}")
    issue(campaign, JrcCampaigns::LaunchFailure.message(e))
  end

  def jobs
    @jobs ||= JrcCampaigns::PendingJobs.new
  end

  def issue(campaign, reason)
    return if campaign.events.where(event_type: 'monitor_alert', occurred_at: 15.minutes.ago..).exists?

    JrcCampaigns::LaunchFailure.alert(campaign, 'monitor_alert', reason)
  end

  def check_schedule(campaign)
    at = campaign.scheduled_at
    return if at > 24.hours.from_now

    if at.future?
      minutes = [15, 60, 1440].find { |n| at <= n.minutes.from_now }
      label = "#{at.to_i}-#{minutes}"
      checks = campaign.events.where(event_type: 'preflight')
      JrcCampaigns::Preflight.new(campaign).record(label) unless checks.exists?(["payload ->> 'checkpoint' = ?", label])
    else
      JrcCampaigns::ScheduleGuard.check!(campaign)
    end
    repair_launch(campaign, at.to_i)
  end

  def repair_launch(campaign, stamp)
    args = [campaign.id, stamp].compact
    return if jobs.include?(JrcCampaigns::LaunchJob, *args)

    campaign.with_lock do
      next unless stamp ? campaign.scheduled? && campaign.scheduled_at.to_i == stamp : campaign.running? && !campaign.latest_execution&.running?

      repairs = campaign.events.where(event_type: 'launch_recovered').where("payload ->> 'stamp' = ?", stamp.to_s)
      next if repairs.count >= 4 || repairs.where(occurred_at: 2.minutes.ago..).exists?

      campaign.ensure_approved!
      campaign.events.create!(event_type: 'launch_recovered', occurred_at: Time.current, payload: { stamp: stamp.to_s })
      campaign.request_launch_job!
    end
  end
end
