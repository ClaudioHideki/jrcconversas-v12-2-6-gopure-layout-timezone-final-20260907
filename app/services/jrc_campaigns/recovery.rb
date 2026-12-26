class JrcCampaigns::Recovery
  LIMIT = 500
  MAX_ATTEMPTS = 4

  def initialize(campaign, jobs)
    @campaign = campaign
    @jobs = jobs
  end

  def perform
    return unless @campaign.running?

    execution = @campaign.latest_execution
    return unless execution&.running?

    @campaign.ensure_approved!
    return unless JrcCampaigns::ScheduleWindow.new(@campaign).next_time(Time.current) <= Time.current

    @first = @campaign.steps.first.id
    pending(execution).find_each(batch_size: LIMIT) do |row|
      break if @count.to_i >= LIMIT

      recover(row)
    end
    @count.to_i
  end

  private

  def pending(execution)
    execution.recipients.where('scheduled_at <= ?', 2.minutes.ago)
             .where("status = 'queued' OR (status IN ('sent','delivered','read') AND metadata ? 'pending_step_id')")
             .where(failed_at: nil, replied_at: nil).includes(:deliveries)
  end

  def recover(row)
    step = row.metadata['pending_step_id'] || @first
    return if @jobs.include?(JrcCampaigns::DispatchStepJob, row.id, step)
    return unless safe?(row, step)

    row.with_lock do
      next unless @campaign.reload.running? && row.execution.running? && safe?(row, step)
      next unless row.scheduled_at && row.scheduled_at <= 2.minutes.ago
      next unless (row.metadata['pending_step_id'] || @first) == step

      retry_step(row, step)
    end
  end

  def safe?(row, step)
    return false unless row.status.in?(%w[queued sent delivered read]) && !row.failed_at && !row.replied_at
    return false if step == @first && (row.sent_at || row.delivered_at || row.read_at)

    row.deliveries.none? do |delivery|
      delivery.status.in?(%w[unknown sending failed]) ||
        (delivery.step_id == step && (!delivery.queued? || delivery.sent_at || delivery.external_id.present?))
    end
  end

  def retry_step(row, step)
    state = row.metadata.fetch('dispatch_recovery', {})
    attempts = state['step'] == step ? state['attempts'].to_i : 0
    return if attempts.positive? && state['after'].to_i > Time.current.to_i
    return if attempts >= MAX_ATTEMPTS

    state = { step: step, attempts: attempts + 1, after: (3 * (2**attempts)).minutes.from_now.to_i }
    row.update!(metadata: row.metadata.merge('dispatch_recovery' => state))
    JrcCampaigns::EventLogger.call(campaign: @campaign, execution: row.execution, recipient: row,
                                   event_type: 'step_requested', payload: { step_id: step, at: Time.current.to_f, recovery: true })
    @count = @count.to_i + 1
    return unless attempts + 1 == MAX_ATTEMPTS

    JrcCampaigns::LaunchFailure.alert(@campaign, 'recovery_limit', 'Limite de recuperação atingido. Confira as pendências antes de intervir.')
  end
end
