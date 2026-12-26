class JrcCampaigns::DispatchStepJob < ApplicationJob
  queue_as :low

  def perform(recipient_id, step_id)
    recipient = JrcCampaigns::Recipient.find_by(id: recipient_id)
    unless recipient
      Rails.logger.warn("Campaign recipient missing id=#{recipient_id} step=#{step_id}")
      return
    end
    return unless recipient.execution.running? && (recipient.campaign.running? || recipient.campaign.paused?)
    return if recipient.scheduled_at&.future?

    step = recipient.campaign.steps.find_by(id: step_id)
    return unless step

    JrcCampaigns::DispatchStepService.new(recipient: recipient, step: step).perform
  end
end
