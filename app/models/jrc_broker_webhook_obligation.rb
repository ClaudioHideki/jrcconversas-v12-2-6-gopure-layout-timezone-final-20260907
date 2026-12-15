# Read-only compatibility record for Service Desk status projection. No capture or dispatch hooks.
class JrcBrokerWebhookObligation < ApplicationRecord
  belongs_to :account
  belongs_to :message

  def self.deliverable_message?(message)
    native_csat = message.template? && message.input_csat? && message.sender_type.nil? && message.sender_id.nil?
    (message.outgoing? || native_csat) && !message.private?
  end
end
