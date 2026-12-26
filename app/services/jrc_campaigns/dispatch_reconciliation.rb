module JrcCampaigns::DispatchReconciliation
  include JrcCampaigns::DispatchConversations

  private

  def reconcile_delivery(delivery)
    recipient.with_lock do
      delivery.reload
      next if delivery.metadata.to_h['reconciled_at'].present?

      record_sent(delivery)
      sync_conversation(delivery)
      delivery.update!(metadata: delivery.metadata.to_h.except('reconciliation_error').merge('reconciled_at' => Time.current.iso8601))
      advance_execution
    end
  end

  def advance_execution
    return if campaign.reload.canceled?
    return JrcCampaigns::ExecutionCompletionService.new(recipient.execution).check! if recipient.failed?

    schedule_next_step_or_finish
  end

  def schedule_next_step_or_finish
    next_step = campaign.steps.where('position > ?', step.position).order(:position).first
    if next_step
      enqueue_step(next_step)
    else
      JrcCampaigns::ExecutionCompletionService.new(recipient.execution).check!
    end
  end

  def handle_failure(delivery, error)
    raise error unless delivery
    return fail_delivery(error) if evolution_rejected?(error)

    save_provider_acceptance(delivery)
    return reconcile_later(delivery, error) if delivery&.sent_at.present?

    if @provider_attempted
      delivery.update!(status: 'unknown', error_message: error.message)
      recipient.update!(error_message: "Resultado do provedor desconhecido; reenvio automático bloqueado: #{error.message}")
      return
    end

    fail_delivery(error)
  end

  def evolution_rejected?(error)
    campaign.pause! if @evolution_connector && @accepted_external_id.blank? && campaign.reload.running?
    return unless @evolution_connector && @provider_attempted

    JrcCampaigns::EvolutionSafetyGate.new(@evolution_connector).halt!(error.message) if @accepted_external_id.blank?
    error.is_a?(JrcCampaigns::EvolutionClient::Rejected)
  end

  def save_provider_acceptance(delivery)
    return unless @accepted_external_id.present? && delivery.reload.sent_at.blank?

    delivery.update!(external_id: @accepted_external_id, status: 'sent', sent_at: Time.current)
  end

  def reconcile_later(delivery, error)
    attempts = delivery.metadata.to_h.fetch('reconciliation_attempts', 0).to_i + 1
    delivery.update!(metadata: delivery.metadata.to_h.merge('reconciliation_error' => error.message, 'reconciliation_attempts' => attempts))
    recipient.update!(error_message: "Enviado; sincronização local pendente: #{error.message}")
    JrcCampaigns::DispatchStepJob.set(wait: 1.minute).perform_later(recipient.id, step.id) if attempts <= 5
  end

  def fail_delivery(error)
    delivery = recipient.deliveries.find_or_initialize_by(step: step)
    delivery.inbox ||= inbox
    delivery.update!(status: 'failed', failed_at: Time.current, error_message: error.message)
    recipient.update!(status: 'failed', failed_at: Time.current, error_message: error.message)
    JrcCampaigns::EventLogger.call(
      campaign: campaign,
      execution: recipient.execution,
      recipient: recipient,
      event_type: 'message_failed',
      payload: { step_id: step.id, error: error.message }
    )
    JrcCampaigns::ExecutionCompletionService.new(recipient.execution).check!
  end

  def accept_delivery(delivery)
    delivery.update!(external_id: @accepted_external_id, status: 'sent', sent_at: Time.current, error_message: nil)
    unless @evolution_connector || @broker_connector || campaign.email?
      JrcCampaigns::MetaStatusService.replay(inbox: inbox,
                                             external_id: @accepted_external_id)
    end
    JrcCampaigns::EvolutionSafetyGate.new(@evolution_connector).complete! if @evolution_connector
    reconcile_delivery(delivery)
  end

  def step_delay(next_step)
    if next_step.only_if_no_reply? && next_step.follow_up_after_hours.present?
      next_step.follow_up_after_hours.hours
    else
      step.delay_after_seconds.seconds
    end
  end

  def record_sent(delivery)
    recipient.update!(status: reconciled_status, sent_at: recipient.sent_at || delivery.sent_at,
                      error_message: recipient.failed? ? recipient.error_message : nil)
    JrcCampaigns::EventLogger.call(
      campaign: campaign, execution: recipient.execution, recipient: recipient, event_type: 'message_sent',
      payload: { step_id: step.id, external_id: delivery.external_id, inbox_id: inbox.id, kind: step.kind }
    )
  end

  def reconciled_status
    recipient.status.in?(%w[delivered read replied failed]) ? recipient.status : 'sent'
  end

  def enqueue_step(next_step)
    wait_time = step_delay(next_step)
    target_time = JrcCampaigns::ScheduleWindow.new(campaign).next_time(Time.current + wait_time)
    recipient.update!(scheduled_at: target_time, metadata: recipient.metadata.to_h.merge('pending_step_id' => next_step.id))
    JrcCampaigns::EventLogger.call(campaign: campaign, execution: recipient.execution, recipient: recipient,
                                   event_type: 'step_requested', payload: { step_id: next_step.id, at: target_time.to_f })
  end
end
