# frozen_string_literal: true

# Explicit maintenance operation; never called by the ordinary HTTP grant endpoint.
# It adds one native unit grant without changing platform identity or functional roles.
class JrcServiceDesk::TechnicalMembershipService
  RESOURCE = 'unit_memberships'
  GRANT_KIND = 'technical_membership'

  def initialize(user_context:)
    @native_context = user_context
  end

  def call(attributes:, reason:, confirmed:, idempotency_key:)
    JrcServiceDesk::StructureContract.confirmation(confirmed)
    values = JrcServiceDesk::Input.attributes(attributes, %w[unit_id account_user_id])
    @attributes = %w[unit_id account_user_id].index_with { |key| JrcServiceDesk::Input.id(values.fetch(key)) }
    @reason = JrcServiceDesk::StructureContract.reason(reason)
    @key = JrcServiceDesk::Input.request_key(idempotency_key)
    @fingerprint = JrcServiceDesk::CanonicalJson.digest('grant_kind' => GRANT_KIND, 'record' => @attributes, 'reason' => @reason)
    JrcServiceDesk::StructureAuthority.new(@native_context).with_lock(RESOURCE) { |context| execute(context) }
  end

  private

  def execute(context)
    unit = unit_for!(context)
    target = technical_member!(context)
    audit = JrcServiceDesk::StructureAudit.new(account: context.account, actor: context.user,
                                               account_user: context.account_user, grant_kind: GRANT_KIND)
    prior = audit.prior(@key)
    return replay(context, unit, target, audit, prior) if prior

    create_grant(context, unit, target, audit)
  end

  def unit_for!(context)
    unit = JrcServiceDesk::Unit.where(account_id: context.account.id).lock.find(@attributes.fetch('unit_id'))
    operator = JrcServiceDesk::OperatorCompany.where(account_id: context.account.id).lock('FOR SHARE').find(unit.operator_company_id)
    raise ArgumentError, 'Inactive unit/operator' unless unit.active? && operator.active?

    unit
  end

  def technical_member!(context)
    member = AccountUser.where(account_id: context.account.id).lock('FOR SHARE').find(@attributes.fetch('account_user_id'))
    user = User.where(id: member.user_id).lock('FOR SHARE').take!
    validate_recipient!(context, member, user)
    member
  end

  def validate_recipient!(context, member, user)
    raise Pundit::NotAuthorizedError, 'Confirmed technical account required' unless user.is_a?(::SuperAdmin) && user.confirmed_at.present?

    native = JrcServiceDesk::OperationalContext.new(account: context.account, user: user, account_user: member)
    raise Pundit::NotAuthorizedError, 'Existing module permission required' unless native.capability?(:module_view)
  end

  def replay(context, unit, target, audit, prior)
    info = audit.metadata(prior)
    unless info['resource'] == RESOURCE && info['grant_kind'] == GRANT_KIND && info['fingerprint'] == @fingerprint
      raise JrcServiceDesk::IdempotencyConflict
    end

    record = JrcServiceDesk::UnitMembership.where(account: context.account, unit: unit,
                                                  account_user: target).find(info.fetch('record_id'))
    JrcServiceDesk::StructureService::Result.new(record: record, audit_id: prior.id)
  end

  def create_grant(context, unit, target, audit)
    record = JrcServiceDesk::UnitMembership.create!(account: context.account, unit: unit, account_user: target, active: true)
    receipt = audit.write!(resource: RESOURCE, record: record, before: nil, key: @key, fingerprint: @fingerprint, reason: @reason)
    JrcServiceDesk::StructureService::Result.new(record: record, audit_id: receipt.id)
  end
end
