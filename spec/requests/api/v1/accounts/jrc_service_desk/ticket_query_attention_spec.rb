# frozen_string_literal: true

require 'rails_helper'

RSpec.describe JrcServiceDesk::TicketQuery, type: :request do
  include_context 'JRC Service Desk domain'
  include JrcServiceDeskLifecycleFixtures
  include ActiveSupport::Testing::TimeHelpers

  let(:base) { "/api/v1/accounts/#{sd_account.id}/jrc_service_desk/tickets" }
  let(:headers) { sd_user.create_new_auth_token }

  around { |example| travel_to(Time.iso8601('2026-09-28T12:00:00Z')) { example.run } }

  it 'keeps account, unit, search and active unassigned filters while paging ten rows without duplicates' do
    sd_as_admin!
    expected = Array.new(11) { |index| sd_ticket(title: "Attention fixture #{index}") }
    sd_ticket(title: 'Different search text')
    sd_ticket(title: 'Attention assigned', assignee_membership: sd_membership)
    resolved = create(:jrc_sd_status, unit: sd_unit, initial: false, phase: 'resolved')
    sd_ticket(title: 'Attention completed').update!(status: resolved)
    create(:jrc_sd_ticket, unit: sd_foreign_unit, title: 'Attention foreign account')
    query = { attention: 'unassigned', unit_id: sd_unit.id, q: 'Attention', per_page: 10 }
    get base, params: query.merge(page: 1), headers: headers.dup
    expect(response).to have_http_status(:ok)
    first = response.parsed_body
    expect(first.fetch('meta')).to include('total' => 11, 'page' => 1, 'per_page' => 10)
    expect(first.fetch('items').length).to eq(10)
    get base, params: query.merge(page: 2), headers: headers.dup
    expect(response).to have_http_status(:ok)
    second = response.parsed_body
    expect(second.fetch('items').length).to eq(1)
    ids = (first.fetch('items') + second.fetch('items')).pluck('id')
    expect(ids.uniq.length).to eq(11)
    expect(ids).to match_array(expected.map { |ticket| ticket.id.to_s })
  end

  it 'requires dashboard capability and separately requires SLA capability for direct breached queries' do
    permissions = %w[module_view tickets_view]
    role = create(:custom_role, account: sd_account, permissions: permissions.map { |key| "jrc_service_desk_#{key}" })
    sd_account_user.update!(custom_role: role)
    get base, params: { attention: 'unassigned' }, headers: headers.dup
    expect(response).to have_http_status(:forbidden)
    role.update!(permissions: (permissions + ['dashboard_view']).map { |key| "jrc_service_desk_#{key}" })
    get base, params: { attention: 'unassigned' }, headers: headers.dup
    expect(response).to have_http_status(:ok)
    get base, params: { attention: 'breached' }, headers: headers.dup
    expect(response).to have_http_status(:forbidden)
    role.update!(permissions: (permissions + %w[dashboard_view sla_view]).map { |key| "jrc_service_desk_#{key}" })
    get base, params: { attention: 'breached' }, headers: headers.dup
    expect(response).to have_http_status(:ok)
    expect(sd_account_user.reload.role).to eq('agent')
  end

  it 'uses only the latest SLA cycle and returns a ticket once when multiple live clocks are breached' do
    sd_as_admin!
    lc_publish(definition: lc_definition(tracked: true))
    breached = sd_ticket
    historical = sd_ticket
    [breached, historical].each do |ticket|
      lc_snapshot(ticket)
      lc_execute(ticket, 'work_status')
    end
    travel_to Time.iso8601('2026-09-29T15:00:00Z')
    old = historical.reload.sla_cycles.last
    current = JrcServiceDesk::SlaCycle.create!(account: sd_account, unit: sd_unit, ticket: historical, number: 2,
                                               started_at: Time.current, lifecycle_policy_version: old.lifecycle_policy_version,
                                               sla_snapshot: old.sla_snapshot)
    attrs = old.sla_clocks.find_by!(kind: 'first_response').attributes.except('id', 'created_at', 'updated_at')
    JrcServiceDesk::SlaClock.create!(attrs.merge('sla_cycle_id' => current.id, 'anchor_at' => Time.current,
                                                 'elapsed_seconds' => 0, 'due_at' => 2.hours.from_now))
    expect(JrcServiceDesk::ClockBreachQuery.running_breaches(breached.sla_cycles.last.sla_clocks).size).to eq(2)
    expect(JrcServiceDesk::ClockBreachQuery.running_breaches(old.sla_clocks).size).to eq(2)
    get base, params: { attention: 'breached', unit_id: sd_unit.id }, headers: headers.dup
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('items').pluck('id')).to eq([breached.id.to_s])
    expect(response.parsed_body.dig('meta', 'total')).to eq(1)
  end

  it 'keeps departmental supervision and rejects selectors for ungranted units' do
    finance = create(:team, account: sd_account)
    support = create(:team, account: sd_account)
    finance_queue = create(:jrc_sd_queue, unit: sd_unit, team: finance)
    support_queue = create(:jrc_sd_queue, unit: sd_unit, team: support)
    visible = sd_ticket(queue: finance_queue, team: finance)
    hidden = sd_ticket(queue: support_queue, team: support, title: 'Hidden department')
    sd_membership.update!(restricted_supervision: true,
                          supervision_grants: [{ queue_id: finance_queue.id, team_id: finance.id,
                                                 permissions: %w[tickets_view dashboard_view sla_view] }])
    get base, params: { attention: 'unassigned', unit_id: sd_unit.id }, headers: headers.dup
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('items').pluck('id')).to eq([visible.id.to_s])
    expect(response.body).not_to include(hidden.title)
    get base, params: { attention: 'unassigned', unit_id: sd_foreign_unit.id }, headers: headers.dup
    expect(response).to have_http_status(:not_found)
    get base, params: { attention: 'unassigned', unit_id: sd_other_unit.id }, headers: headers.dup
    expect(response).to have_http_status(:not_found)
  end

  it 'rejects unsupported attention filters and rechecks membership revocation between direct API calls' do
    row = sd_ticket
    get base, params: { attention: 'all; DROP TABLE accounts' }, headers: headers.dup
    expect(response).to have_http_status(:unprocessable_entity)
    get base, params: { attention: 'unassigned' }, headers: headers.dup
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('items').pluck('id')).to eq([row.id.to_s])
    sd_membership.update!(active: false)
    get base, params: { attention: 'unassigned' }, headers: headers.dup
    expect(response).to have_http_status(:forbidden)
    expect(response.body).not_to include(row.title)
  end
end
