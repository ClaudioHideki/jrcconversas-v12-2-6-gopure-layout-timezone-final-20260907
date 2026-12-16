# frozen_string_literal: true

require 'rails_helper'

RSpec.describe JrcServiceDesk::TechnicalMembershipService, type: :service do
  include_context 'JRC Service Desk domain'
  let(:technical_user) { create(:user, type: 'SuperAdmin') }
  let(:target) { create(:account_user, account: sd_account, user: technical_user, role: :agent) }
  let(:identity) { { account: sd_account, user: target.user, account_user: target } }
  let(:service) { described_class.new(user_context: sd_context) }
  let(:attributes) { { unit_id: sd_unit.id, account_user_id: target.id } }
  let(:parameters) do
    { attributes: attributes, reason: 'Explicit account owner authorization', confirmed: true, idempotency_key: 'technical-unit-grant' }
  end

  before do
    sd_account_user.update!(role: :administrator)
    target
  end

  it 'grants only the selected unit and preserves other account boundaries' do
    other_flags = sd_foreign_account.attributes.slice('feature_flags', 'feature_flags_ext_1')
    result = service.call(**parameters)
    expect(result.record).to have_attributes(account_id: sd_account.id, unit_id: sd_unit.id, account_user_id: target.id,
                                             active: true, administrative_actor: false, availability: 'unavailable')
    context = JrcServiceDesk::UiContextService.new(user_context: identity).call
    expect(context[:available]).to be(true)
    expect(context[:units].map { |row| row[:id] }).to eq([sd_unit.id.to_s])
    expect(JrcServiceDesk::OperationalContext.new(identity).unit_allowed?(sd_other_unit)).to be(false)
    expect(JrcServiceDesk::OperationalContext.new(identity).unit_allowed?(sd_foreign_unit)).to be(false)
    expect(sd_foreign_account.reload.attributes.slice('feature_flags', 'feature_flags_ext_1')).to eq(other_flags)
  end

  it 'audits the explicit authorization and preserves the native role and platform identity' do
    result = service.call(**parameters)
    expect(JrcServiceDesk::StructureContext.new(identity).available?).to be(false)
    expect(target.reload.role).to eq('agent')
    expect(target.custom_role_id).to be_nil
    expect(technical_user.reload.type).to eq('SuperAdmin')
    metadata = JSON.parse(Audited::Audit.find(result.audit_id).comment)
    expect(metadata).to include('grant_kind' => 'technical_membership', 'account_id' => sd_account.id,
                                'author_account_user_id' => sd_account_user.id, 'reason' => parameters[:reason])
    expect(metadata.fetch('after').fetch('account_user_id')).to eq(target.id)
  end

  it 'replays the same grant without duplicating memberships or audit records and rejects a changed request key payload' do
    result = service.call(**parameters)
    audit_count = Audited::Audit.count
    repeated = service.call(**parameters)
    expect(repeated.record.id).to eq(result.record.id)
    expect(repeated.audit_id).to eq(result.audit_id)
    expect(Audited::Audit.count).to eq(audit_count)
    expect(JrcServiceDesk::UnitMembership.where(account_user: target, unit: sd_unit).count).to eq(1)
    expect { service.call(**parameters, reason: 'Different authorization') }.to raise_error do |error|
      expect(error.class.name).to eq('JrcServiceDesk::IdempotencyConflict')
    end
  end

  it 'requires explicit confirmation and rejects body ownership or capability fields' do
    expect { service.call(**parameters, confirmed: false) }.to raise_error(ArgumentError)
    expect { service.call(**parameters, attributes: attributes.merge(account_id: sd_foreign_account.id)) }.to raise_error(ArgumentError)
    expect { service.call(**parameters, attributes: attributes.merge(active: true)) }.to raise_error(ArgumentError)
    expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
  end

  it 'keeps the ordinary client grant service closed to technical account recipients' do
    normal = JrcServiceDesk::StructureService.new(user_context: sd_context)
    request = { resource: 'unit_memberships', attributes: attributes.merge(active: true),
                reason: parameters[:reason], idempotency_key: 'ordinary-technical-attempt' }
    expect { normal.create(**request) }.to raise_error do |error|
      expect(error.class.name).to eq('Pundit::NotAuthorizedError')
    end
    expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
  end

  it 'rejects a foreign unit and a foreign account member' do
    foreign_member = create(:account_user, account: sd_foreign_account, user: technical_user)
    expect { service.call(**parameters, attributes: attributes.merge(unit_id: sd_foreign_unit.id)) }.to raise_error do |error|
      expect(error.class.name).to eq('ActiveRecord::RecordNotFound')
    end
    expect { service.call(**parameters, attributes: attributes.merge(account_user_id: foreign_member.id)) }.to raise_error do |error|
      expect(error.class.name).to eq('ActiveRecord::RecordNotFound')
    end
    expect(JrcServiceDesk::UnitMembership.where(account_user: [target, foreign_member])).to be_empty
  end

  it 'rejects an unconfirmed technical identity' do
    technical_user.update!(confirmed_at: nil)
    expect { service.call(**parameters) }.to raise_error do |error|
      expect(error.class.name).to eq('Pundit::NotAuthorizedError')
    end
    expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
  end

  it 'requires a technical recipient rather than replacing the ordinary client flow' do
    ordinary = create(:account_user, account: sd_account)
    expect { service.call(**parameters, attributes: attributes.merge(account_user_id: ordinary.id)) }.to raise_error do |error|
      expect(error.class.name).to eq('Pundit::NotAuthorizedError')
    end
  end

  it 'rejects an agent, a technical actor and a revoked structural authority' do
    sd_account_user.update!(role: :agent)
    expect { service.call(**parameters) }.to raise_error do |error|
      expect(error.class.name).to eq('Pundit::NotAuthorizedError')
    end
    sd_account_user.update!(role: :administrator)
    sd_user.update!(type: 'SuperAdmin')
    expect { service.call(**parameters) }.to raise_error do |error|
      expect(error.class.name).to eq('Pundit::NotAuthorizedError')
    end
    sd_user.update!(type: nil)
    sd_account.disable_features!('jrc_service_desk')
    expect { service.call(**parameters) }.to raise_error do |error|
      expect(error.class.name).to eq('Pundit::NotAuthorizedError')
    end
    expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
  end

  it 'rejects an inactive unit or operator' do
    sd_unit.update!(active: false)
    expect { service.call(**parameters) }.to raise_error(ArgumentError)
    sd_unit.update!(active: true)
    sd_operator.update!(active: false)
    expect { service.call(**parameters) }.to raise_error(ArgumentError)
    expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
  end

  it 'allows ordinary audited revocation and does not resurrect a revoked grant on replay' do
    result = service.call(**parameters)
    revision = JrcServiceDesk::StructureRecords.revision('unit_memberships', result.record)
    normal = JrcServiceDesk::StructureService.new(user_context: sd_context)
    normal.update(resource: 'unit_memberships', record_id: result.record.id, attributes: { active: false },
                  reason: 'Explicit revocation', idempotency_key: 'revoke-technical', expected_revision: revision)
    replay = service.call(**parameters)
    expect(replay.record.active?).to be(false)
    expect(JrcServiceDesk::ModulePolicy.new(identity, :service_desk).show?).to be(false)
    expect(target.reload.role).to eq('agent')
  end

  it 'requires the technical recipient to already have the functional module capability' do
    role = create(:custom_role, account: sd_account, permissions: [])
    target.update!(custom_role_id: role.id)
    expect { service.call(**parameters) }.to raise_error do |error|
      expect(error.class.name).to eq('Pundit::NotAuthorizedError')
    end
    expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
  end

  it 'rejects an idempotency key already used by an ordinary client grant' do
    ordinary = create(:account_user, account: sd_account)
    normal = JrcServiceDesk::StructureService.new(user_context: sd_context)
    normal.create(resource: 'unit_memberships', attributes: { unit_id: sd_unit.id, account_user_id: ordinary.id, active: true },
                  reason: parameters[:reason], idempotency_key: parameters[:idempotency_key])
    expect { service.call(**parameters) }.to raise_error do |error|
      expect(error.class.name).to eq('JrcServiceDesk::IdempotencyConflict')
    end
    expect(JrcServiceDesk::UnitMembership.where(account_user: target)).to be_empty
  end

  it 'completes access for twelve native identities with the production role categories without changing their profiles' do
    2.times { create(:account_user, account: sd_account, user: create(:user, type: 'SuperAdmin'), role: :administrator) }
    3.times { create(:account_user, account: sd_account, role: :administrator) }
    normal = JrcServiceDesk::StructureService.new(user_context: sd_context)
    5.times do
      member = create(:account_user, account: sd_account, role: :agent)
      normal.create(resource: 'unit_memberships', attributes: { unit_id: sd_unit.id, account_user_id: member.id, active: true },
                    reason: 'Synthetic client access', idempotency_key: "client-rollout-#{member.id}")
    end
    members = sd_account.account_users.includes(:user).order(:id).to_a
    profiles = members.map { |member| [member.id, member.role, member.custom_role_id, member.user.type] }
    service.call(**parameters)
    contexts = members.map do |member|
      JrcServiceDesk::UiContextService.new(user_context: { account: sd_account, user: member.user, account_user: member }).call
    end
    expect(contexts.size).to eq(12)
    expect(contexts).to all(include(available: true))
    expect(contexts.map { |context| context[:units].map { |unit| unit[:id] } }).to all(eq([sd_unit.id.to_s]))
    expect(sd_account.account_users.includes(:user).order(:id).map { |member| [member.id, member.role, member.custom_role_id, member.user.type] })
      .to eq(profiles)
  end
end
