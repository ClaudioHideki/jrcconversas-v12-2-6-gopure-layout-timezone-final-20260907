class JrcNico::OfferInterest
  def initialize(message)
    @message = message
    @phones = JrcCampaigns::Response.phone_forms(JrcCampaigns::PhoneNormalizer.call(message.conversation.contact_inbox.source_id))
  end

  def recipient
    return if phones.empty? || message.sender != message.conversation.contact
    return if JrcCampaigns::Response.stopped?(message.account, phones.first)

    matches = []
    interests.find_each do |interest|
      candidate = resolve(interest)
      next unless candidate

      matches << candidate
      break if matches.size > 1
    end
    matches.first if matches.one?
  end

  private

  attr_reader :message, :phones

  def interests
    replies = Message.where(account_id: message.account_id, inbox_id: message.inbox_id, sender: message.sender,
                            message_type: :incoming, private: false).select(:id)
    JrcCampaigns::Response.where(account_id: message.account_id, phone: phones, kind: 'interest', message_id: replies)
                          .where('created_at <= ?', message.created_at)
  end

  def resolve(interest)
    campaign = message.account.jrc_campaigns.find_by(id: interest.campaign_id)
    return unless invitation?(campaign, interest)

    candidate = sent_recipient(campaign, interest)
    return unless candidate

    sequence = JrcNico::OfferContext.sequence_for(message, candidate)
    return unless sequence && sequence.id == interest.sequence_id && sequence.settings['nico'] == true

    candidate if current?(sequence, interest.offer_index)
  end

  def invitation?(campaign, interest)
    campaign && campaign.metadata['phase'] == 'invite' && campaign.metadata['offer_index'] == interest.offer_index
  end

  def sent_recipient(campaign, interest)
    campaign.recipients.where(inbox_id: message.inbox_id, phone_number: interest.phone, failed_at: nil)
            .where('sent_at <= ?', interest.created_at).reorder(sent_at: :desc).first
  end

  def current?(sequence, index)
    offer = sequence.offers.fetch(index)
    finish = JrcCampaigns::SequenceBuilder::ZONE.strptime("#{offer.fetch('date')} #{offer.fetch('end')}", '%Y-%m-%d %H:%M')
    return false if Time.current >= finish

    opening = sequence.campaigns.find_by("metadata ->> 'offer_index' = ? AND metadata ->> 'phase' = 'open'", index.to_s)
    opening && !opening.canceled? && !opening.paused?
  end
end
