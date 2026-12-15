# Read-only projection used by Service Desk. No repair/import command or send callback.
class JrcBroker::ProjectionReceipt
  POINTER = 'jrc_delivery_projection_audit_id'.freeze
  DISPLAY = 'jrc_delivery_projection'.freeze
  ACTION = 'jrc_channel_receipt'.freeze

  def self.current(message, attrs)
    audit_id = attrs[POINTER]
    return unless audit_id.is_a?(Integer) && audit_id.positive?

    audit = Audited::Audit.find_by(id: audit_id, auditable_type: 'Message', auditable_id: message.id,
                                  associated_type: 'Account', associated_id: message.account_id, action: ACTION)
    receipt = audit&.audited_changes
    return unless receipt && receipt['inbox_id'] == message.inbox_id && receipt['conversation_id'] == message.conversation_id

    receipt
  end

end
