# frozen_string_literal: true

# Server-side account opt-in. This policy grants a unit, never native capabilities.
class JrcServiceDesk::AutomaticAccessPolicyService
  KEY = 'jrc_service_desk_automatic_access'
  NAMESPACE = 'jrc_service_desk_automatic_access_policy_v1'

  def initialize(user_context:)
    @native_context = user_context
  end

  def call(unit_id:, enabled:, confirmed:, reason:, idempotency_key:)
    JrcServiceDesk::StructureContract.confirmation(confirmed)
    raise ArgumentError, 'Explicit enabled boolean required' unless [true, false].include?(enabled)

    @values = { 'unit_id' => JrcServiceDesk::Input.id(unit_id), 'enabled' => enabled,
                'reason' => JrcServiceDesk::StructureContract.reason(reason) }
    @key = JrcServiceDesk::Input.request_key(idempotency_key)
    @fingerprint = JrcServiceDesk::CanonicalJson.digest(@values)
    JrcServiceDesk::StructureAuthority.new(@native_context).with_lock('unit_memberships') { |context| configure(context) }
  end

  private

  def configure(context)
    unit = unit_for!(context)
    prior = Audited::Audit.find_by(request_uuid: request_uuid(context))
    return replay(prior) if prior

    account = context.account.reload
    before = account.internal_attributes[KEY]
    receipt = audit(context, unit, before)
    settings = account.internal_attributes.except(KEY)
    settings[KEY] = { 'unit_id' => unit.id, 'authorization_audit_id' => receipt.id } if @values.fetch('enabled')
    account.update!(internal_attributes: settings)
    receipt
  end

  def unit_for!(context)
    unit = JrcServiceDesk::Unit.where(account_id: context.account.id).lock.find(@values.fetch('unit_id'))
    operator = JrcServiceDesk::OperatorCompany.where(account_id: context.account.id).lock('FOR SHARE').find(unit.operator_company_id)
    raise ArgumentError, 'Inactive unit/operator' if @values.fetch('enabled') && !(unit.active? && operator.active?)

    unit
  end

  def request_uuid(context)
    digest = JrcServiceDesk::CanonicalJson.digest('account_id' => context.account.id, 'author_user_id' => context.user.id, 'key' => @key)
    "jrc-sd-auto-policy-#{digest}"
  end

  def replay(receipt)
    metadata = JSON.parse(receipt.comment)
    raise JrcServiceDesk::IdempotencyConflict unless metadata['namespace'] == NAMESPACE && metadata['fingerprint'] == @fingerprint

    receipt
  end

  def audit(context, unit, before)
    metadata = @values.merge('namespace' => NAMESPACE, 'account_id' => context.account.id,
                             'author_account_user_id' => context.account_user.id, 'fingerprint' => @fingerprint, 'before' => before)
    Audited::Audit.create!(auditable: unit, associated: unit, user: context.user, action: 'update',
                           audited_changes: { KEY => [before, @values.except('reason')] },
                           comment: JrcServiceDesk::CanonicalJson.dump(metadata), request_uuid: request_uuid(context))
  end
end
