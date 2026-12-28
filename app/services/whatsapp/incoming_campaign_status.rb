module Whatsapp::IncomingCampaignStatus
  private

  def track_campaign_reply
    return if JrcCampaigns::SequenceReply.new(@message, messages_data.first).perform

    JrcCampaigns::ReplyTrackerService.call(contact: @contact, inbox: @inbox, conversation: @conversation)
  end

  def process_statuses
    @processed_params[:statuses].each do |status|
      record_marketing_refusal(status)
      JrcCampaigns::MetaStatusService.record(inbox: inbox, external_id: status[:id], status: status[:status],
                                             errors: status[:errors], timestamp: status[:timestamp])
      next unless find_message_by_source_id(status[:id])

      update_whatsapp_identifiers_from_status(status)
      update_message_with_status(@message, status)
    rescue ArgumentError => e
      Rails.logger.warn("[WHATSAPP_STATUS] inbox_id=#{inbox.id} error_class=#{e.class}")
    end
  end

  def record_marketing_refusal(status)
    return unless status[:status] == 'failed' && status[:recipient_id].present? && JrcCampaigns::MarketingRefusal.error(status[:errors])

    JrcCampaigns::MarketingRefusal.record(inbox.account, status[:recipient_id])
  end

  def update_message_with_status(message, status)
    ranks = { 'sent' => 0, 'delivered' => 1, 'read' => 2 }
    next_status = status[:status].to_s
    return unless %w[sent delivered read failed].include?(next_status)
    return if (message.read? || message.delivered?) && next_status == 'failed'
    return if ranks.fetch(next_status, 3) < ranks.fetch(message.status, -1)

    apply_status(message, status)
  end

  def apply_status(message, status)
    message.status = status[:status]
    if status[:status] == 'failed' && status[:errors].present?
      error = status[:errors]&.first
      message.external_error = "#{error[:code]}: #{error[:title]}"
    end
    message.save!
  end
end
