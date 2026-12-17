# frozen_string_literal: true

require 'rails_helper'

RSpec.describe JrcServiceDesk::AutomaticMembershipService, :sd_concurrency, type: :service do
  self.use_transactional_tests = false
  include_context 'JRC Service Desk domain'
  include JrcServiceDeskConcurrency

  let(:target) { create(:account_user, account: sd_account, role: :agent) }

  before do
    sd_as_admin!
    JrcServiceDesk::AutomaticAccessPolicyService.new(user_context: sd_context).call(
      unit_id: sd_unit.id, enabled: true, confirmed: true, reason: 'Synthetic concurrent enrollment authorization',
      idempotency_key: 'concurrent-auto-policy'
    )
    target
  end

  it 'creates exactly one grant and receipt when creation and confirmation jobs execute concurrently' do
    id = target.id
    results = concurrently(Array.new(3) { -> { described_class.new.call(id).id } })
    expect(results).to all(be_a(Integer))
    expect(results.uniq.size).to eq(1)
    expect(JrcServiceDesk::UnitMembership.operational.where(account_user: target, unit: sd_unit).count).to eq(1)
    expect(Audited::Audit.where(request_uuid: described_class.key(target, sd_unit)).count).to eq(1)
  end

  it 'preserves revocation while an automatic job concurrently retries the same recipient' do
    grant = described_class.new.call(target.id)
    revision = JrcServiceDesk::StructureRecords.revision('unit_memberships', grant)
    native = sd_context
    id = target.id
    operations = [
      -> { described_class.new.call(id).id },
      lambda do
        JrcServiceDesk::StructureService.new(user_context: native).update(
          resource: 'unit_memberships', record_id: grant.id, attributes: { active: false }, expected_revision: revision,
          reason: 'Explicit concurrent revocation', idempotency_key: 'concurrent-revoke-auto'
        ).record.id
      end
    ]
    outcomes = concurrently(operations)
    expect(outcomes).to all(eq(grant.id))
    expect(grant.reload).not_to be_active
    described_class.new.call(id)
    expect(grant.reload).not_to be_active
  end
end
