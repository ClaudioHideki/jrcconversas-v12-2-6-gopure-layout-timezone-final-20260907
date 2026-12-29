require 'rails_helper'

RSpec.describe 'Campaign health activity', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:headers) { admin.create_new_auth_token }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
  end
  let(:campaign) { account.jrc_campaigns.create!(name: 'Synthetic', created_by: admin, status: 'completed') }
  let(:execution) { campaign.executions.create!(run_number: 1, status: 'completed') }
  let(:path) { "/api/v1/accounts/#{account.id}/jrc_campaigns/health" }
  let(:step) { campaign.steps.create!(kind: 'text', position: 0, body: 'Synthetic', template_name: 'sale', template_language: 'pt_BR') }

  before { account.enable_features!('jrc_campaigns') }

  def record(age, code = nil)
    phone = "+55119999900#{age}"
    row = execution.recipients.create!(campaign: campaign, inbox: inbox, phone_number: phone, destination: phone,
                                       status: 'sent', metadata: { meta_error_code: code })
    row.deliveries.create!(step: step, inbox: inbox, status: 'sent', sent_at: age.days.ago,
                           failed_at: code && 1.hour.ago, read_at: code ? nil : 1.hour.ago)
  end

  it 'counts each attempt once independently of Meta samples and excludes other accounts' do
    record(6)
    record(10, '131049')
    record(20, '131050')
    record(31, '131049')
    other = create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    expect(other.account_id).not_to eq(account.id)
    { 7 => 1, 15 => 2, 30 => 3 }.each do |days, count|
      get path, params: { activity_days: days }, headers: headers
      expect(response).to have_http_status(:ok)
      result = response.parsed_body.fetch('activity')
      expect(result.keys).to eq([inbox.id.to_s])
      expect(result.values.first['rows']).to contain_exactly(
        include('template' => 'sale/pt_BR', 'sent' => count, 'failed' => count - 1, 'delivered' => 1, 'read' => 1,
                'errors' => { '131049' => days >= 15 ? 1 : 0, '131050' => days == 30 ? 1 : 0 })
      )
    end
  end

  it 'rejects unsupported periods' do
    get path, params: { activity_days: 90 }, headers: headers
    expect(response).to have_http_status(:unprocessable_entity)
  end
end
