require 'rails_helper'

RSpec.describe 'WhatsApp template inbox authorization', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false,
                              validate_provider_config: false, message_templates: templates)
  end
  let(:inbox) { channel.inbox }
  let(:team) { create(:team, account: account) }
  let(:chat) { create(:conversation, account: account, inbox: inbox, team: team) }
  let(:path) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}" }
  let(:catalog) { "#{path}/whatsapp_templates" }
  let(:templates) do
    Array.new(17) do |i|
      { 'name' => "modelo_#{i}", 'language' => 'pt_BR', 'status' => 'APPROVED', 'id' => i.to_s,
        'components' => [{ 'type' => 'BODY', 'text' => 'Olá {{1}}' }] }
    end
  end
  let(:rule) { { enabled: true, favorite: true, team_ids: [team.id], bindings: { 'body.1' => 'contact.name' } } }

  shared_examples 'template management' do
    it 'loads the administrative catalog and only teams from this account' do
      team
      create_list(:team, 6, account: account)
      create(:team)
      get catalog, params: { management: true }, headers: manager.create_new_auth_token
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['templates'].size).to eq(17)
      expect(response.parsed_body['teams'].size).to eq(7)
      expect(response.parsed_body['can_manage']).to be(true)
    end

    it 'synchronizes against a simulated Cloud provider' do
      stub_request(:get, %r{/message_templates\?limit=100}).to_return(
        body: { data: templates.first(2) }.to_json, headers: { 'Content-Type' => 'application/json' }
      )
      post "#{path}/refresh_whatsapp_templates", headers: manager.create_new_auth_token
      expect(response).to have_http_status(:ok)
      expect(channel.reload.message_templates.size).to eq(2)
    end

    it 'edits team visibility, favorites and variable bindings' do
      patch "#{path}/update_whatsapp_template_rule", params: { template_key: 'modelo_0|pt_BR', rule: rule },
                                                     headers: manager.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig('template', 'jrc')).to include(rule.deep_stringify_keys)
    end

    it 'limits history to public template messages from the current inbox' do
      attrs = { 'template_params' => { 'name' => 'modelo_0' } }
      sent = create(:message, account: account, inbox: inbox, conversation: chat, message_type: :outgoing, additional_attributes: attrs)
      create(:message, account: account, inbox: inbox, conversation: chat, private: true, additional_attributes: attrs)
      create(:message, account: account, inbox: create(:inbox, account: account), additional_attributes: attrs)
      get "#{path}/whatsapp_template_logs", headers: manager.create_new_auth_token
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['entries'].pluck('id')).to eq([sent.id])
    end
  end

  context 'with an administrator' do
    let(:manager) { admin }

    it_behaves_like 'template management'
  end

  context 'with an authorized SuperAdmin' do
    let(:manager) { create(:super_admin) }

    before do
      create(:account_user, account: account, user: manager, role: :agent)
      create(:inbox_member, inbox: inbox, user: manager)
    end

    it_behaves_like 'template management'
  end

  it 'filters the accessible conversation by approval, enabled state and team' do
    templates.last['status'] = 'PENDING'
    create(:inbox_member, inbox: inbox, user: agent)
    service = Whatsapp::TemplateCatalogService.new(inbox: inbox, user: admin)
    service.update_rule!('modelo_0|pt_BR', rule.deep_stringify_keys)
    service.update_rule!('modelo_1|pt_BR', { 'enabled' => false })
    service.update_rule!('modelo_2|pt_BR', { 'team_ids' => [create(:team, account: account).id] })
    get catalog, params: { conversation_id: chat.display_id }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['templates'].pluck('name')).to match_array(([0] + (3..15).to_a).map { |n| "modelo_#{n}" })
    expect(response.parsed_body).to include('teams' => [], 'can_manage' => false, 'variable_sources' => [])
  end

  it 'rejects conversations outside the selected inbox and absent conversation context' do
    create(:inbox_member, inbox: inbox, user: agent)
    other = create(:conversation, account: account, inbox: create(:inbox, account: account))
    get catalog, params: { conversation_id: other.display_id }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:not_found)
    get catalog, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:forbidden)
  end

  it 'does not expose restricted templates when the conversation has no team' do
    create(:inbox_member, inbox: inbox, user: agent)
    chat.update!(team: nil)
    Whatsapp::TemplateCatalogService.new(inbox: inbox, user: admin).update_rule!('modelo_0|pt_BR', rule.deep_stringify_keys)
    get catalog, params: { conversation_id: chat.display_id }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['templates'].pluck('name')).not_to include('modelo_0')
  end

  it 'does not expose a foreign inbox even to the local administrator' do
    other = create(:inbox, account: create(:account))
    get "/api/v1/accounts/#{account.id}/inboxes/#{other.id}/whatsapp_templates", params: { management: true }, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)
  end

  it 'respects participating-only roles even inside an assigned inbox' do
    create(:inbox_member, inbox: inbox, user: agent)
    role = create(:custom_role, account: account, permissions: ['conversation_participating_manage'])
    account.account_users.find_by!(user: agent).update!(custom_role: role)
    chat.update!(assignee: admin)
    get catalog, params: { conversation_id: chat.display_id }, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects rules using a team from another account' do
    patch "#{path}/update_whatsapp_template_rule", params: { template_key: 'modelo_0|pt_BR', rule: { team_ids: [create(:team).id] } },
                                                   headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
  end

  { whatsapp_templates: :get, refresh_whatsapp_templates: :post, update_whatsapp_template_rule: :patch,
    whatsapp_template_logs: :get }.each do |action, verb|
    it "denies #{action} across accounts, unassigned inboxes and agent management" do
      foreign = create(:user, account: create(:account), role: :administrator)
      public_send(verb, "#{path}/#{action}", headers: foreign.create_new_auth_token)
      expect(response.status).to be_in([401, 403])
      public_send(verb, "#{path}/#{action}", params: { conversation_id: chat.display_id }, headers: agent.create_new_auth_token)
      expect(response).to have_http_status(:unauthorized)
      create(:inbox_member, inbox: inbox, user: agent)
      public_send(verb, "#{path}/#{action}", params: { management: true }, headers: agent.create_new_auth_token)
      expect(response).to have_http_status(action == :whatsapp_templates ? :forbidden : :unauthorized)
    end
  end
end
