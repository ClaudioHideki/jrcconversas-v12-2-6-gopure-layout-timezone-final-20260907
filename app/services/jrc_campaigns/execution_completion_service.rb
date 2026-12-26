class JrcCampaigns::ExecutionCompletionService
  def initialize(execution)
    @execution = execution
    @campaign = execution.campaign
  end

  def check!
    execution.refresh_counters!
    campaign.refresh_counters!
    return if pending?

    campaign.with_lock do
      next unless campaign.running? && execution.reload.running?
      next if pending?

      execution.update!(status: 'completed', completed_at: Time.current)
      JrcCampaigns::EventLogger.call(campaign: campaign, execution: execution, event_type: 'execution_completed')
      schedule_recurrence_or_complete
    end
  end

  private

  attr_reader :execution, :campaign

  def pending?
    execution.recipients.where(JrcCampaigns::Progress::PENDING).exists?
  end

  def schedule_recurrence_or_complete
    next_time = JrcCampaigns::RecurrenceService.new(campaign).next_time
    if next_time
      campaign.update!(status: 'scheduled', scheduled_at: next_time)
      campaign.request_launch_job!
    else
      campaign.update!(status: 'completed', completed_at: Time.current)
    end
  end
end
