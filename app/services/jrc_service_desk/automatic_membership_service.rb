# frozen_string_literal: true

# Executes a previously authorized account policy, rechecking its live boundaries.
class JrcServiceDesk::AutomaticMembershipService
  def self.key(member, unit)
    "jrc-sd-auto-member-#{member.account_id}-#{unit.id}-#{member.id}"
  end

  def call(account_user_id)
    member = AccountUser.find_by(id: account_user_id)
    return unless member

    member.account.with_lock do
      account = member.account
      policy = account.internal_attributes[JrcServiceDesk::AutomaticAccessPolicyService::KEY]
      next unless policy && account.active? && account.feature_enabled?('jrc_service_desk')

      current = confirmed_member(account, member)
      enroll(account, current, policy) if current
    end
  end

  private

  def confirmed_member(account, member)
    user = User.where(id: member.user_id).lock('FOR SHARE').take
    return unless user&.confirmed_at

    AccountUser.where(id: member.id, account_id: account.id, user_id: user.id).lock('FOR SHARE').take
  end

  def enroll(account, member, policy)
    unit = JrcServiceDesk::Unit.where(account_id: account.id).lock('FOR SHARE').find(policy.fetch('unit_id'))
    operator = JrcServiceDesk::OperatorCompany.where(account_id: account.id).lock('FOR SHARE').find(unit.operator_company_id)
    return unless unit.active? && operator.active?

    existing = JrcServiceDesk::UnitMembership.operational.find_by(account_id: account.id, unit_id: unit.id, account_user_id: member.id)
    return existing if existing
    return if Audited::Audit.exists?(request_uuid: self.class.key(member, unit))

    grant = JrcServiceDesk::UnitMembership.create!(account: account, unit: unit, account_user: member, active: true)
    audit(grant, policy)
    grant
  end

  def audit(grant, policy)
    metadata = { 'namespace' => 'jrc_service_desk_automatic_membership_v1', 'account_id' => grant.account_id,
                 'unit_id' => grant.unit_id, 'account_user_id' => grant.account_user_id,
                 'authorization_audit_id' => policy.fetch('authorization_audit_id') }
    Audited::Audit.create!(auditable: grant, associated: grant.unit, user: nil, username: 'Service Desk automatic enrollment', action: 'create',
                           audited_changes: JrcServiceDesk::StructureRecords.attributes('unit_memberships', grant),
                           comment: JrcServiceDesk::CanonicalJson.dump(metadata), request_uuid: self.class.key(grant.account_user, grant.unit))
  end
end
