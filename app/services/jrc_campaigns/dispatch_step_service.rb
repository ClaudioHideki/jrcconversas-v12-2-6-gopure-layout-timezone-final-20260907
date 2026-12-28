class JrcCampaigns::DispatchStepService
  include JrcCampaigns::DispatchReconciliation

  include JrcCampaigns::DispatchProviders

  def initialize(recipient:, step:)
    @recipient = recipient
    @step = step
    @campaign = recipient.campaign
    @inbox = recipient.inbox
  end

  def perform
    prepare_dispatch
    delivery = recipient.deliveries.find_by(step: step)
    return reconcile_delivery(delivery) if delivery&.sent_at.present?
    return unless ready_for_delivery?(delivery)

    delivery = claim_delivery
    send_claimed(delivery) if delivery && !defer_for_campaign_state(delivery)
  rescue JrcCampaigns::MediaGuard::Unavailable => e
    pause_for_media(delivery, e)
  rescue JrcCampaigns::EvolutionSafetyGate::Throttled => e
    retry_throttled(delivery, e)
  rescue JrcCampaigns::EvolutionSafetyGate::Halted => e
    pause_halted(delivery, e)
  rescue StandardError => e
    handle_failure(delivery, e)
  end

  private

  attr_reader :recipient, :step, :campaign, :inbox

  def pause_for_media(delivery, error)
    raise error if @provider_attempted || !delivery

    JrcCampaigns::MediaGuard.pause!(campaign, delivery, recipient, error.message)
  end

  def claim_delivery
    # Commit the claim before crossing the provider boundary. A crashed/overlapping
    # job must never reclaim a request whose external outcome could be unknown.
    recipient.with_lock do
      delivery = recipient.deliveries.find_or_initialize_by(step: step)
      next unless delivery.new_record? || delivery.queued?
      next if delivery.external_id.present? || delivery.sent_at || delivery.failed_at
      next if recipient.status.in?(%w[failed canceled skipped])

      delivery.update!(inbox: inbox, status: 'sending')
      recipient.update!(status: 'processing', metadata: recipient.metadata.to_h.except('pending_step_id'))
      delivery
    end
  end

  def sending_rejection
    campaign.reload.ensure_approved!
    return JrcCampaigns::AudienceConfirmation::MESSAGE unless JrcCampaigns::AudienceConfirmation.new(campaign).includes_recipient?(recipient)
    return 'A mensagem não pertence à campanha aprovada.' unless step.campaign_id == campaign.id

    contact_rejection
  rescue ActiveRecord::RecordInvalid => e
    e.record.errors.full_messages.join(', ')
  end

  def contact_rejection
    return 'Contato bloqueado.' if recipient.contact&.reload&.blocked?
    return nil if campaign.email?

    eligibility.rejection_reason
  end

  def defer_for_campaign_state(delivery)
    campaign.reload
    return false if campaign.running?

    @deferred_for_campaign_state = true
    recipient.with_lock do
      defer_recipient(delivery)
    end
    true
  end

  def defer_for_send_window(delivery)
    target = JrcCampaigns::ScheduleWindow.new(campaign).next_time(Time.current)
    return false unless target.future?

    defer_until(delivery, target)
  end

  def defer_until(delivery, target)
    delivery.update!(status: 'queued')
    recipient.update!(status: 'queued', scheduled_at: target, metadata: recipient.metadata.to_h.merge('pending_step_id' => step.id))
    JrcCampaigns::DispatchStepJob.set(wait_until: target).perform_later(recipient.id, step.id)
    @deferred_for_campaign_state = true
    true
  end

  def eligibility
    JrcCampaigns::EligibilityPolicy.new(account: campaign.account, phone_number: recipient.phone_number, contact: recipient.contact,
                                        purpose: @evolution_connector || @broker_connector ? 'whatsapp_campaigns' : nil)
  end

  def skip_delivery(delivery, reason)
    delivery.update!(status: 'skipped', error_message: reason)
    recipient.update!(status: 'skipped', error_message: reason, metadata: recipient.metadata.to_h.except('pending_step_id'))
    JrcCampaigns::ExecutionCompletionService.new(recipient.execution).check!
  end

  def renderer
    @renderer ||= JrcCampaigns::TemplateRenderer.new(recipient: recipient, inbox: inbox)
  end

  def effective_value(key, fallback)
    override = step.inbox_overrides.to_h[inbox.id.to_s] || step.inbox_overrides.to_h[inbox.id]
    override&.fetch(key, nil).presence || fallback
  end

  def prepare_dispatch
    @provider_attempted = false
    @accepted_external_id = nil
    @deferred_for_campaign_state = false
    @evolution_connector = inbox.channel_type == 'Channel::Api' ? JrcCampaigns::EvolutionConnector.for(inbox) : nil
    @broker_connector = inbox.channel_type == 'Channel::Api' ? JrcCampaigns::BrokerConnector.for(inbox) : nil
  end

  def ready_for_delivery?(delivery)
    campaign.reload
    return if campaign.canceled?

    if campaign.paused?
      recipient.update!(metadata: recipient.metadata.to_h.merge('pending_step_id' => step.id))
      return
    end
    return if recipient.status.in?(%w[failed canceled skipped])

    return if already_claimed?(delivery)

    pending_reply?
  end

  def pending_reply?
    return true unless step.only_if_no_reply? && recipient.replied_at.present?

    recipient.update!(metadata: recipient.metadata.to_h.except('pending_step_id'))
    JrcCampaigns::ExecutionCompletionService.new(recipient.execution).check!
    false
  end

  def already_claimed?(delivery)
    return false unless delivery && !delivery.queued?

    if delivery.status == 'sending' && delivery.metadata.to_h['broker_connector'] && delivery.metadata['message_id']
      JrcCampaigns::BrokerStatusJob.perform_later('campaign', delivery.id)
    end
    true
  end

  def send_claimed(delivery)
    rejection = sending_rejection
    return skip_delivery(delivery, rejection) if rejection
    return if defer_for_send_window(delivery)

    return dispatch_broker(delivery) if @broker_connector

    @accepted_external_id = dispatch_message(delivery)
    return if @deferred_for_campaign_state
    raise 'O provedor não retornou o identificador da mensagem' if @accepted_external_id.blank?

    accept_delivery(delivery)
  end

  def retry_throttled(delivery, error)
    delivery.update!(status: 'queued')
    target_time = JrcCampaigns::ScheduleWindow.new(campaign).next_time(error.retry_at)
    recipient.update!(status: 'queued', scheduled_at: target_time, metadata: recipient.metadata.to_h.merge('pending_step_id' => step.id))
    JrcCampaigns::DispatchStepJob.set(wait_until: target_time).perform_later(recipient.id, step.id)
  end

  def pause_halted(delivery, error)
    delivery.update!(status: 'queued', error_message: error.message)
    recipient.update!(status: 'queued', error_message: error.message, metadata: recipient.metadata.to_h.merge('pending_step_id' => step.id))
    campaign.pause! if campaign.reload.running?
  end

  def defer_recipient(delivery)
    if campaign.paused?
      delivery.update!(status: 'queued')
      recipient.update!(status: 'queued', metadata: recipient.metadata.to_h.merge('pending_step_id' => step.id))
    else
      delivery.update!(status: 'skipped', error_message: 'Campanha não está em execução.')
      recipient.update!(status: campaign.canceled? ? 'canceled' : 'skipped', metadata: recipient.metadata.to_h.except('pending_step_id'))
    end
  end
end
