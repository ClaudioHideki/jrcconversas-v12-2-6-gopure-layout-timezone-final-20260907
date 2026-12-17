# frozen_string_literal: true

require 'rails_helper'

RSpec.describe JrcServiceDesk::AutomaticMembershipJob, type: :job do
  include_context 'JRC Service Desk domain'
  include ActiveJob::TestHelper

  let(:policy_service) { JrcServiceDesk::AutomaticAccessPolicyService.new(user_context: sd_context) }
  let(:target_user) { create(:user) }
  let(:target) { create(:account_user, account: sd_account, user: target_user, role: :agent) }
  let(:identity) { { account: sd_account, user: target_user, account_user: target } }

  before { sd_account_user.update!(role: :administrator) }

  context 'with an explicit account policy' do
    before do
      policy_service.call(unit_id: sd_unit.id, enabled: true, confirmed: true,
                          reason: 'Future members authorized by account owner', idempotency_key: 'auto-access-test')
      sd_account.reload
    end

    it 'automatically enrolls a newly added confirmed agent in only the configured unit' do
      perform_enqueued_jobs(only: described_class) { target }
      grant = JrcServiceDesk::UnitMembership.operational.find_by!(account_user: target)
      expect(grant).to have_attributes(unit_id: sd_unit.id, active: true, availability: 'unavailable', team_id: nil, queue_id: nil)
      native = JrcServiceDesk::OperationalContext.new(identity)
      expect(native.unit_scope.pluck(:id)).to eq([sd_unit.id])
      expect(native.capability?(:tickets_create)).to be(true)
      expect(native.capability?(:unit_memberships_manage)).to be(false)
      expect(target.reload.role).to eq('agent')
    end

    it 'automatically enrolls a technical agent without granting structural authority or changing its global type' do
      target_user.update!(type: 'SuperAdmin')
      perform_enqueued_jobs(only: described_class) { target }
      technical_identity = identity.merge(user: SuperAdmin.find(target_user.id))
      expect(JrcServiceDesk::OperationalContext.new(technical_identity).unit_scope.pluck(:id)).to eq([sd_unit.id])
      expect(JrcServiceDesk::StructureContext.new(technical_identity).available?).to be(false)
      expect(target.reload.role).to eq('agent')
      expect(target_user.reload.type).to eq('SuperAdmin')
    end

    it 'preserves the native administrator profile and its existing capabilities' do
      perform_enqueued_jobs(only: described_class) do
        create(:account_user, account: sd_account, user: target_user, role: :administrator)
      end
      member = sd_account.account_users.find_by!(user: target_user)
      native = JrcServiceDesk::OperationalContext.new(account: sd_account, user: target_user, account_user: member)
      expect(native.capability?(:unit_memberships_manage)).to be(true)
      expect(native.administrator?).to be(true)
      expect(member.reload.role).to eq('administrator')
    end

    it 'waits for confirmation and automatically processes acceptance of the native invitation' do
      target_user.update!(confirmed_at: nil)
      perform_enqueued_jobs(only: described_class) { target }
      expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
      perform_enqueued_jobs(only: described_class) { target_user.confirm }
      expect(JrcServiceDesk::UnitMembership.operational.where(account_user: target, unit: sd_unit, active: true).count).to eq(1)
    end

    it 'preserves a restrictive custom role and applies later role changes through the existing capability engine' do
      role = create(:custom_role, account: sd_account, permissions: ['conversation_manage'])
      target.update!(custom_role: role)
      described_class.perform_now(target.id)
      expect(JrcServiceDesk::OperationalContext.new(identity).capability?(:module_view)).to be(false)
      expect(target.reload.custom_role_id).to eq(role.id)
      role.update!(permissions: ['jrc_service_desk_module_view'])
      native = JrcServiceDesk::OperationalContext.new(identity)
      expect(native.capability?(:module_view)).to be(true)
      expect(native.capability?(:tickets_create)).to be(false)
      expect(native.unit_scope.pluck(:id)).to eq([sd_unit.id])
    end

    it 'deduplicates job deliveries and records the original policy authorization without impersonating the recipient' do
      target
      2.times { described_class.perform_now(target.id) }
      grant = JrcServiceDesk::UnitMembership.operational.find_by!(account_user: target)
      receipts = Audited::Audit.where(auditable: grant, request_uuid: JrcServiceDesk::AutomaticMembershipService.key(target, sd_unit))
      expect(receipts.count).to eq(1)
      expect(receipts.first.user_id).to be_nil
      policy = sd_account.reload.internal_attributes.fetch(JrcServiceDesk::AutomaticAccessPolicyService::KEY)
      expect(JSON.parse(receipts.first.comment)).to include('authorization_audit_id' => policy.fetch('authorization_audit_id'))
    end

    it 'preserves manual memberships and never resurrects revoked grants' do
      grant = create(:jrc_sd_membership, unit: sd_unit, account_user: target, active: false, availability: 'paused')
      described_class.perform_now(target.id)
      expect(grant.reload).to have_attributes(active: false, availability: 'paused')
      expect(JrcServiceDesk::UnitMembership.where(account_user: target).count).to eq(1)
    end

    it 'does not recreate an automatically granted membership removed after its audited creation' do
      described_class.perform_now(target.id)
      JrcServiceDesk::UnitMembership.operational.find_by!(account_user: target).destroy!
      described_class.perform_now(target.id)
      expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
    end

    it 'rechecks opt-in and feature revocation even for jobs already queued' do
      target
      sd_account.disable_features!('jrc_service_desk')
      described_class.perform_now(target.id)
      expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
      sd_account.enable_features!('jrc_service_desk')
      policy_service.call(unit_id: sd_unit.id, enabled: false, confirmed: true, reason: 'Disable new enrollment', idempotency_key: 'disable-auto')
      described_class.perform_now(target.id)
      expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
    end

    it 'does not enroll a foreign account user or a user removed before job execution' do
      foreign = create(:account_user, account: sd_foreign_account, user: target_user)
      described_class.perform_now(foreign.id)
      expect(JrcServiceDesk::UnitMembership.where(account_user: foreign)).to be_empty
      target.destroy!
      expect { described_class.perform_now(target.id) }.not_to raise_error
    end

    it 'stops enrollment while the configured unit or its operator is inactive' do
      target
      sd_unit.update!(active: false)
      described_class.perform_now(target.id)
      sd_unit.update!(active: true)
      sd_operator.update!(active: false)
      described_class.perform_now(target.id)
      expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
    end
  end

  it 'does not enqueue or grant access for accounts without an explicit policy' do
    expect { target }.not_to have_enqueued_job(described_class)
    sd_account.name = 'Unsaved account form change'
    expect { described_class.enqueue_for(target) }.not_to have_enqueued_job(described_class)
    expect(sd_account.name).to eq('Unsaved account form change')
    described_class.perform_now(target.id)
    expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
  end
end
