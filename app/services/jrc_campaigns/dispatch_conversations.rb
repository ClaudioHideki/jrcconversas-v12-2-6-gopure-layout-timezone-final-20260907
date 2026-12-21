module JrcCampaigns::DispatchConversations
  private

  def attach_existing_conversation
    return if recipient.conversation_id.present? || recipient.contact.blank?

    conversation = recipient.contact.conversations.where(inbox_id: inbox.id).order(updated_at: :desc).first
    recipient.update!(conversation: conversation) if conversation
  end

  def record_conversation_message(delivery, external_id)
    conversation = recipient.conversation
    return unless conversation
    return if conversation.messages.exists?(source_id: external_id)

    message = conversation.messages.build(
      account: campaign.account,
      inbox: inbox,
      sender: nil,
      message_type: step.kind == 'template' ? 'template' : 'outgoing',
      content: conversation_message_content,
      source_id: external_id,
      additional_attributes: {
        'jrc_campaign_id' => campaign.id,
        'jrc_campaign_execution_id' => recipient.execution_id,
        'jrc_campaign_step_id' => step.id
      }
    )
    add_external_attachment(message)
    message.save!
    delivery.update!(metadata: delivery.metadata.to_h.merge('message_id' => message.id))
  end

  def conversation_message_content
    body = renderer.render(effective_value('body', step.body)).to_s
    return body if body.present?

    step.template_name.to_s
  end

  def add_external_attachment(message)
    return unless %w[image document video audio].include?(step.kind)

    file_type = { 'image' => 'image', 'video' => 'video', 'document' => 'file', 'audio' => 'file' }.fetch(step.kind)
    message.attachments.build(
      account: campaign.account,
      file_type: file_type,
      external_url: effective_value('media_url', step.media_url)
    )
  end

  def create_conversation_if_requested
    return if campaign.conversation_mode == 'reply_only'
    return if recipient.conversation_id.present?
    return unless recipient.contact

    contact_inbox = find_contact_inbox
    conversation = recipient.contact.conversations.where(inbox_id: inbox.id).order(created_at: :desc).first
    conversation ||= new_conversation(contact_inbox)
    recipient.update!(conversation: conversation)
  end

  def sync_conversation(delivery)
    return if campaign.email? || delivery.metadata.to_h['broker_connector']

    if @evolution_connector
      record_evolution_message(delivery)
    else
      attach_existing_conversation
      create_conversation_if_requested
      record_conversation_message(delivery, delivery.external_id)
    end
  end

  def find_contact_inbox
    recipient.contact.contact_inboxes.find_or_create_by!(inbox: inbox) do |record|
      record.source_id = recipient.phone_number.delete_prefix('+')
    end
  end

  def new_conversation(contact_inbox)
    Conversation.create!(
      account: campaign.account,
      inbox: inbox,
      contact: recipient.contact,
      contact_inbox: contact_inbox,
      status: campaign.conversation_mode == 'pending' ? 'pending' : 'open'
    )
  end
end
