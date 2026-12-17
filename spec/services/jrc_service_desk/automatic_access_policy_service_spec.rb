# frozen_string_literal: true

require 'rails_helper'

RSpec.describe JrcServiceDesk::AutomaticAccessPolicyService, type: :service do
  include_context 'JRC Service Desk domain'

  let(:service) { described_class.new(user_context: sd_context) }
  let(:parameters) do
    { unit_id: sd_unit.id, enabled: true, confirmed: true, reason: 'Account owner authorized future members',
      idempotency_key: 'automatic-access-policy' }
  end

  before { sd_account_user.update!(role: :administrator) }

  it 'stores an audited account opt-in for exactly one unit, preserving unrelated settings and other accounts' do
    sd_account.update!(internal_attributes: { 'preserved' => 'value' })
    receipt = service.call(**parameters)
    policy = sd_account.reload.internal_attributes.fetch(described_class::KEY)
    expect(policy).to eq('unit_id' => sd_unit.id, 'authorization_audit_id' => receipt.id)
    expect(sd_account.internal_attributes['preserved']).to eq('value')
    expect(sd_foreign_account.reload.internal_attributes).not_to have_key(described_class::KEY)
    expect(receipt.user_id).to eq(sd_user.id)
    expect(JSON.parse(receipt.comment)).to include('account_id' => sd_account.id, 'unit_id' => sd_unit.id,
                                                   'author_account_user_id' => sd_account_user.id, 'enabled' => true)
  end

  it 'requires confirmation, a reason and existing structural authority' do
    expect { service.call(**parameters, confirmed: false) }.to raise_error(ArgumentError)
    expect { service.call(**parameters, reason: '') }.to raise_error(ArgumentError)
    sd_account_user.update!(role: :agent)
    expect { service.call(**parameters) }.to raise_error(Pundit::NotAuthorizedError)
    expect(sd_account.reload.internal_attributes).not_to have_key(described_class::KEY)
  end

  it 'rejects foreign units and inactive structures without enabling any policy' do
    expect { service.call(**parameters, unit_id: sd_foreign_unit.id) }.to raise_error(ActiveRecord::RecordNotFound)
    sd_operator.update!(active: false)
    expect { service.call(**parameters) }.to raise_error(ArgumentError)
    sd_operator.update!(active: true)
    sd_unit.update!(active: false)
    expect { service.call(**parameters) }.to raise_error(ArgumentError)
    expect(sd_account.reload.internal_attributes).not_to have_key(described_class::KEY)
  end

  it 'is idempotent, rejects changed payloads and never reenables a disabled policy on replay' do
    receipt = service.call(**parameters)
    expect(service.call(**parameters).id).to eq(receipt.id)
    expect { service.call(**parameters, unit_id: sd_other_unit.id) }.to raise_error(JrcServiceDesk::IdempotencyConflict)
    service.call(**parameters, enabled: false, idempotency_key: 'disable-automatic-access')
    expect(service.call(**parameters).id).to eq(receipt.id)
    expect(sd_account.reload.internal_attributes).not_to have_key(described_class::KEY)
    expect(sd_membership.reload).to be_active
  end

  it 'keeps technical SuperAdmin actors and disabled accounts outside structural administration' do
    sd_user.update!(type: 'SuperAdmin')
    technical = { account: sd_account, user: SuperAdmin.find(sd_user.id), account_user: sd_account_user }
    expect { described_class.new(user_context: technical).call(**parameters) }.to raise_error(Pundit::NotAuthorizedError)
    sd_user.update!(type: nil)
    sd_account.disable_features!('jrc_service_desk')
    expect { service.call(**parameters) }.to raise_error(Pundit::NotAuthorizedError)
  end
end
