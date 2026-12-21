module JrcCampaigns::DispatchConnectors
  private

  def dispatch_broker(delivery)
    @broker_connector.ready!(campaign.created_by)
    return if defer_for_campaign_state(delivery)

    rejection = sending_rejection
    return skip_delivery(delivery, rejection) if rejection

    delivery.update!(metadata: delivery.metadata.to_h.merge('broker_connector' => @broker_connector.public_configuration))
    message = send_broker(delivery)
    recipient.update!(contact: message.conversation.contact, conversation: message.conversation)
  end

  def dispatch_evolution(delivery)
    validate_evolution!
    client = JrcCampaigns::EvolutionClient.new(@evolution_connector)
    delivery.update!(metadata: delivery.metadata.to_h.merge('evolution_connector' => @evolution_connector.public_configuration))
    client.verify_sender!
    # Preflight may take time: recheck approval, cancellation and revocation at the send boundary.
    @deferred_for_campaign_state = defer_for_campaign_state(delivery)
    return if @deferred_for_campaign_state

    rejection = sending_rejection
    raise ArgumentError, rejection if rejection

    send_evolution(client, delivery)
  end

  def record_evolution_message(delivery)
    raw_id = delivery.metadata.to_h['evolution_id'].presence || delivery.external_id.split(':', 4).last
    message = evolution_message(raw_id)
    recipient.update!(contact: message.conversation.contact, conversation: message.conversation)
    delivery.update!(metadata: delivery.metadata.to_h.merge('message_id' => message.id, 'evolution_id' => raw_id))
    JrcCampaigns::EvolutionStatusJob.set(wait: 1.minute).perform_later('campaign', delivery.id)
  end

  def send_broker(delivery)
    values = %w[kind body media_url file_name media_asset_id].index_with { |key| renderer.render(effective_value(key, step.public_send(key))) }
    JrcCampaigns::BrokerMessageSender.call(
      delivery: delivery, user: campaign.created_by, phone_number: recipient.phone_number, step: values,
      conversation_status: campaign.conversation_mode == 'open' ? 'open' : 'pending',
      attributes: { 'campaign_id' => campaign.id, 'jrc_campaign_id' => campaign.id,
                    'jrc_campaign_broker_delivery_id' => delivery.id,
                    'jrc_campaign_execution_id' => recipient.execution_id, 'jrc_campaign_step_id' => step.id }
    )
  end

  def send_evolution(client, delivery)
    raw_id = submit_evolution(client)
    @accepted_external_id = "evolution:#{inbox.account_id}:#{inbox.id}:#{raw_id}"
    delivery.update!(metadata: delivery.metadata.to_h.merge('evolution_id' => raw_id))
    @accepted_external_id
  end

  def evolution_message(raw_id)
    JrcCampaigns::EvolutionMessageRecorder.call(
      account: campaign.account, inbox: inbox, phone_number: recipient.phone_number, external_id: raw_id,
      kind: step.kind, body: renderer.render(effective_value('body', step.body)), media_url: effective_value('media_url', step.media_url),
      media_asset_id: effective_value('media_asset_id', step.media_asset_id),
      attributes: { 'jrc_campaign_id' => campaign.id, 'jrc_campaign_execution_id' => recipient.execution_id, 'jrc_campaign_step_id' => step.id }
    )
  end

  def validate_evolution!
    next_time = JrcCampaigns::ScheduleWindow.new(campaign).next_time(Time.current)
    raise JrcCampaigns::EvolutionSafetyGate::Throttled, next_time if next_time.future?

    raise ArgumentError, 'Template Meta exige uma caixa WhatsApp oficial.' if step.kind == 'template'
    return unless recipient.phone_number.delete_prefix('+') == @evolution_connector.sender_number

    raise ArgumentError, 'O número remetente não pode ser o destinatário da campanha.'
  end

  def submit_evolution(client)
    JrcCampaigns::EvolutionSafetyGate.new(@evolution_connector).reserve!
    @provider_attempted = true
    client.send_message(
      phone_number: recipient.phone_number, kind: step.kind, body: renderer.render(effective_value('body', step.body)),
      media_url: effective_value('media_url', step.media_url), file_name: effective_value('file_name', step.file_name),
      media_asset_id: effective_value('media_asset_id', step.media_asset_id)
    )
  end
end
