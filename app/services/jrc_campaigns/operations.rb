class JrcCampaigns::Operations
  def initialize(campaign, user)
    @campaign = campaign
    @user = user
  end

  def perform(action, confirmation)
    if action == 'validate'
      reason = JrcCampaigns::Preflight.new(@campaign).record('manual')
      raise JrcCampaigns::ScheduleGuard::Closed, reason if reason

      return { valid: true }
    end
    raise ArgumentError unless confirmation.present? && confirmation == @campaign.approved_digest

    return start_now(confirmation) if action == 'start_now'
    raise ArgumentError unless action == 'recover' && @campaign.running?

    { recovered: JrcCampaigns::Recovery.new(@campaign, JrcCampaigns::PendingJobs.new).perform.to_i }
  end

  private

  def start_now(confirmation)
    @campaign.with_lock do
      raise ArgumentError unless @campaign.trigger_type == 'scheduled' && @campaign.editable? && @campaign.approved_digest == confirmation
      raise ArgumentError if @campaign.latest_execution&.running?

      JrcCampaigns::ScheduleGuard.check!(@campaign, Time.current, manual: true)
      JrcCampaigns::Preflight.new(@campaign).check!
      @campaign.events.create!(event_type: 'manual_start', occurred_at: Time.current, payload: { user_id: @user.id })
      @campaign.update!(status: 'running', started_at: Time.current, last_error: nil)
      @campaign.request_launch_job!
    end
    { started: true }
  end
end
