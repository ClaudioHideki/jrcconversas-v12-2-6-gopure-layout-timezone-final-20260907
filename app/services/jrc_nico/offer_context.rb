class JrcNico::OfferContext
  def self.enqueue(message, recipient, phones, reference)
    recipient, anchor = recipient ? [recipient, message.created_at] : follow_up(message, phones, reference)
    return unless recipient
    return unless sequence_for(message, recipient)&.settings&.fetch('nico', false) == true

    JrcNico::OfferReplyJob.set(wait: 2.seconds).perform_later(message.id, recipient.id, anchor&.to_i, message.conversation.assignee_id)
  end

  def self.follow_up(message, phones, reference)
    previous = message.conversation.messages.where(message_type: :outgoing, private: false)
                      .where('id < ? AND created_at >= ?', message.id, 2.hours.ago).reorder(id: :desc).first
    if continuation?(previous, message, reference)
      return linked_reply(message, phones, previous) unless previous.additional_attributes['offer_by_interest']

      return interest_reply(message, previous)
    end
    return if reference.present? || previous&.additional_attributes&.key?('campaign_interest_id')

    [JrcNico::OfferInterest.new(message).recipient, nil]
  end

  def self.interest_reply(message, previous)
    candidate = JrcNico::OfferInterest.new(message).recipient
    [candidate, nil] if candidate && candidate.id == previous.additional_attributes['campaign_interest_id']
  end

  def self.linked_reply(message, phones, previous)
    key = previous.additional_attributes['campaign_interest_id']
    recipient = JrcCampaigns::Recipient.find_by(id: key, inbox: message.inbox, phone_number: phones)
    anchor = Time.zone.at(previous.additional_attributes['offer_started_at'] || previous.created_at.to_i)
    return [recipient, anchor] if anchor > 2.hours.ago

    interest_reply(message, previous)
  end

  def self.continuation?(previous, message, reference)
    return false unless previous && previous.sender_id.nil? && previous.additional_attributes['campaign_interest_id']
    return false if reference.present? && previous.source_id != reference

    previous.additional_attributes['offer_owner'] == message.conversation.assignee_id
  end

  def self.sequence_for(message, recipient)
    campaign = recipient.campaign
    return unless campaign.account_id == message.account_id && recipient.inbox_id == message.inbox_id && recipient.sent_at
    return if campaign.canceled? || campaign.paused? || recipient.failed_at

    JrcCampaigns::Sequence.find_by(account_id: message.account_id, inbox_id: message.inbox_id, id: campaign.metadata['sequence_id'])
  end

  attr_reader :message, :recipient, :sequence, :conversation, :anchor

  def initialize(message, recipient, anchor, assignee)
    @message = message
    @recipient = recipient
    @conversation = message.conversation
    @anchor = anchor
    @assignee = assignee
    @sequence = self.class.sequence_for(message, recipient)
  end

  def offer
    sequence.offers.fetch(recipient.campaign.metadata.fetch('offer_index'))
  end

  def eligible?
    return false unless active? && valid_contact? && unanswered? && available?

    Conversations::MessageWindowService.new(conversation).can_reply?
  end

  private

  def active?
    sequence && sequence.settings['nico'] == true && allowed_account? && fresh_message? &&
      conversation.open? && conversation.assignee_id == @assignee
  end

  def fresh_message?
    message.incoming? && !message.private? && message.content.present? && message.created_at > 5.minutes.ago &&
      valid_origin?
  end

  def valid_origin?
    return Time.zone.at(anchor) > 2.hours.ago if anchor

    JrcNico::OfferInterest.new(message).recipient == recipient
  end

  def allowed_account?
    account = message.account
    boxes = Array(account.custom_attributes['nico_inbox_ids']).map(&:to_i)
    account.active? && account.feature_enabled?('jrc_campaigns') && account.custom_attributes['nico_enabled'] == true &&
      (boxes.empty? || boxes.include?(message.inbox_id)) && message.inbox.channel.try(:provider) == 'whatsapp_cloud'
  end

  def valid_contact?
    forms = JrcCampaigns::Response.phone_forms(recipient.phone_number)
    source = JrcCampaigns::PhoneNormalizer.call(conversation.contact_inbox.source_id)
    return false unless forms.include?(source) && message.sender == conversation.contact

    forms.none? do |phone|
      JrcCampaigns::EligibilityPolicy.new(account: message.account, contact: conversation.contact, phone_number: phone).rejection_reason
    end
  end

  def unanswered?
    messages = conversation.messages
    return false if messages.where('id > ?', message.id).exists?(message_type: %i[incoming outgoing])
    return false if human_handling?(messages)

    messages.where(message_type: :outgoing, private: false, sender_type: 'User')
            .where('created_at >= ?', recipient.sent_at).none?
  end

  def human_handling?(messages)
    handoff = messages.where("additional_attributes ->> 'offer_handoff' = 'true' AND created_at >= ?", recipient.sent_at)
                      .reorder(id: :desc).first
    return false unless handoff
    return true if handoff.additional_attributes['offer_handoff_required']
    return true if messages.where('id > ?', handoff.id).exists?(message_type: :activity)

    original = messages.find_by(id: handoff.additional_attributes['nico_offer_reply_to'], message_type: :incoming)
    return true unless original&.content.present? && original.sender == conversation.contact

    JrcNico::OfferDialogue.handoff?(JrcCampaigns::SequenceReply.normalize(original.content))
  end

  def available?
    !conversation.assignee_agent_bot_id && !JrcFlows::Access.inbox_bot_owned?(conversation) &&
      !JrcFlowRun.live.exists?(conversation: conversation) &&
      !JrcNico::Delegation.active.exists?(conversation_id: conversation.id)
  end
end
