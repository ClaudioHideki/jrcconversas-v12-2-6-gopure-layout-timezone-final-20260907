module JrcCampaigns::DispatchProviders
  include JrcCampaigns::DispatchConnectors

  private

  def dispatch_message(delivery)
    return dispatch_evolution(delivery) if @evolution_connector

    if campaign.email?
      @provider_attempted = true
      return dispatch_email(delivery).fetch(:external_id)
    end

    JrcCampaigns::OfficialMetaRoute.assert!(inbox)
    channel = inbox.channel
    raise 'A caixa selecionada não é WhatsApp' unless channel.is_a?(Channel::Whatsapp)

    if step.kind == 'template'
      send_template(channel, delivery)
    else
      send_freeform(channel, delivery)
    end
  end

  def dispatch_email(delivery)
    result = send_email
    recipient.update!(contact: result[:contact], conversation: result[:conversation])
    delivery.update!(metadata: delivery.metadata.to_h.merge('message_id' => result[:message].id))
    result
  end

  def email_conversation_status
    campaign.conversation_mode == 'open' ? 'open' : 'pending'
  end

  def send_template(channel, delivery)
    template_info = JrcCampaigns::TemplateConfiguration.new(inbox: inbox, step: step.attributes).payload(renderer: renderer)

    return if defer_or_skip_promotion(delivery)

    deliver_template(channel, template_info)
  end

  def defer_or_skip_promotion(delivery)
    return true if defer_for_campaign_state(delivery) || defer_for_send_window(delivery)

    return false unless campaign.sequence_expired? || eligibility.safety_rejection_reason.present?

    @deferred_for_campaign_state = true
    skip_delivery(delivery, 'Janela encerrada ou promoções recusadas.')
    true
  end

  def deliver_template(channel, template_info)
    proxy = JrcCampaigns::ProviderMessageProxy.new(kind: 'text', body: '')
    @provider_attempted = true
    external_id = JrcCampaigns::TemplateRoute.deliver(channel, recipient.phone_number, template_info, proxy)
    raise proxy.external_error if external_id.blank? && proxy.external_error.present?

    external_id
  end

  def ensure_freeform_allowed!
    conversation = eligibility.freeform_conversation!(inbox)
    recipient.update!(conversation: conversation) unless recipient.conversation_id == conversation.id
  end

  def send_freeform(channel, delivery)
    ensure_freeform_allowed!
    body = renderer.render(effective_value('body', step.body))
    proxy = JrcCampaigns::ProviderMessageProxy.new(
      kind: step.kind,
      body: body,
      media_url: effective_value('media_url', step.media_url),
      file_name: effective_value('file_name', step.file_name)
    )
    return if defer_or_skip_promotion(delivery)

    @provider_attempted = true
    external_id = channel.send_message(recipient.phone_number, proxy)
    raise proxy.external_error if external_id.blank? && proxy.external_error.present?

    external_id
  end

  def send_email
    JrcCampaigns::EmailSender.new(
      account: campaign.account,
      user: campaign.created_by,
      inbox: inbox,
      email: recipient.email,
      name: recipient.name,
      subject: render_email_field('subject'),
      body: render_email_field('body'),
      media_asset_id: effective_value('media_asset_id', step.media_asset_id),
      conversation: recipient.conversation,
      conversation_status: email_conversation_status,
      additional_attributes: email_attributes
    ).perform
  end

  def render_email_field(key)
    renderer.render(effective_value(key, step.public_send(key)))
  end

  def email_attributes
    { 'campaign_id' => campaign.id, 'jrc_campaign_id' => campaign.id,
      'jrc_campaign_execution_id' => recipient.execution_id, 'jrc_campaign_step_id' => step.id }
  end
end
