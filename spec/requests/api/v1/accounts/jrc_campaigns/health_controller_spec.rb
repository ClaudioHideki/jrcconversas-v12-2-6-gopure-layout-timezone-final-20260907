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

  it 'protects an unrated template independently of the dashboard period and preserves official stops' do
    profile = JrcCampaigns::HealthProfile.create!(account: account)
    info = { name: 'sale', lang_code: 'pt_BR' }
    policy = -> { JrcCampaigns::QualityPolicy.new(profile.reload, inbox, info) }
    record(10, '131050')
    record(3, '131049')
    expect(policy.call).not_to be_caution
    patch path, params: { settings: { internal_guard: true } }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(policy.call).to be_caution
    expect(policy.call.reason).to be_nil
    record(2, '131050')
    expect(policy.call.reason).to include('JRC bloqueou sale/pt_BR')
    expect(JrcCampaigns::QualityPolicy.new(profile, inbox, info.merge(name: 'other')).reason).to be_nil
    profile.configure!('pause' => ['UNKNOWN'])
    expect(policy.call.reason).to include('UNKNOWN')
  end

  it 'slows queued deliveries even with zero limits and pauses on a new refusal' do
    JrcCampaigns::HealthProfile.create!(account: account, settings: { 'internal_guard' => true })
    record(3, '131049')
    first = record(4)
    second = record(5)
    info = { name: 'sale', lang_code: 'pt_BR' }
    reserve = ->(item) { JrcCampaigns::TrafficGate.new(item.recipient, item, info).reserve }
    [first, second].each { |item| item.update!(status: 'sending', sent_at: nil, read_at: nil) }
    freeze_time do
      expect(reserve.call(first)).to be_nil
      expect(reserve.call(second).first).to eq(:wait)
      record(1, '131050')
      expect(reserve.call(second).first).to eq(:pause)
    end
  end

  it 'rejects unsupported periods' do
    get path, params: { activity_days: 90 }, headers: headers
    expect(response).to have_http_status(:unprocessable_entity)
  end
end
