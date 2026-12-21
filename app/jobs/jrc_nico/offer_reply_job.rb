class JrcNico::OfferReplyJob < ApplicationJob
  queue_as :default

  def perform(message_id, recipient_id, anchor, assignee)
    message = Message.find_by(id: message_id)
    recipient = JrcCampaigns::Recipient.find_by(id: recipient_id)
    return unless message && recipient

    context = JrcNico::OfferContext.new(message, recipient, anchor, assignee)
    return unless context.eligible?

    topic = JrcNico::OfferAnswer.new(context).topic
    message.account.with_lock do
      context.conversation.with_lock do
        current = JrcNico::OfferContext.new(message.reload, recipient.reload, anchor, assignee)
        respond(current, topic) if current.eligible?
      end
    end
  end

  private

  def respond(context, topic)
    body = JrcNico::OfferAnswer.new(context).render(topic)
    attributes = { nico_offer_reply_to: context.message.id, sequence_id: context.sequence.id }
    if body.present?
      attributes[:campaign_interest_id] = context.recipient.id
      attributes[:offer_started_at] = context.anchor
      attributes[:offer_by_interest] = true unless context.anchor
      attributes[:offer_owner] = context.conversation.assignee_id
    else
      attributes[:offer_handoff] = true
      attributes[:offer_handoff_required] = true
      post(context, 'NICO · Dúvida da campanha aguardando atendimento humano.', attributes, true)
      body = 'Vou deixar sua mensagem com a equipe para que uma pessoa possa ajudar.'
    end
    post(context, body, attributes, false)
  end

  def post(context, body, attributes, internal)
    context.conversation.messages.create!(account: context.message.account, inbox: context.message.inbox,
                                          message_type: :outgoing, private: internal, content: body,
                                          additional_attributes: attributes)
  end
end
