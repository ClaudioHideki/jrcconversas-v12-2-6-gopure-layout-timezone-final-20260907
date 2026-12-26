# Events and dated recipient rows are committed together. The sweep repairs lost Redis writes.
class JrcCampaigns::WorkPublisher
  def initialize(event)
    @event = event
  end

  def perform
    case @event.event_type
    when 'execution_started' then publish_recipients
    when 'launch_requested' then publish_launch
    when 'step_requested' then enqueue(@event.recipient_id, @event.payload.fetch('step_id'), Time.at(@event.payload.fetch('at')))
    end
  rescue StandardError => e
    Rails.logger.error("Campaign publication pending event=#{@event.id} error=#{e.class}")
    @event.campaign.events.create!(event_type: 'publication_pending', occurred_at: Time.current,
                                   payload: { event_id: @event.id, error: e.class.name })
  end

  private

  def publish_recipients
    step = @event.campaign.steps.first
    @event.execution.recipients.where(status: 'queued').select(:id, :scheduled_at).find_each(batch_size: 500) do |row|
      enqueue(row.id, step.id, row.scheduled_at)
    end
  end

  def enqueue(id, step, at)
    result = JrcCampaigns::DispatchStepJob.set(wait_until: at).perform_later(id, step)
    raise 'Redis enqueue refused' unless result
  end

  def publish_launch
    at = @event.payload['scheduled_for']
    return JrcCampaigns::LaunchJob.perform_later(@event.campaign_id) unless at

    JrcCampaigns::LaunchJob.set(wait_until: Time.at(at)).perform_later(@event.campaign_id, at)
  end
end
