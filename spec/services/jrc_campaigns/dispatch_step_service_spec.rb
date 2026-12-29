require 'rails_helper'

RSpec.describe JrcCampaigns::DispatchStepService do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:provider) { 'whatsapp_cloud' }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: provider, sync_templates: false, validate_provider_config: false).inbox
  end
  let(:contacts) { Array.new(3) { |index| create(:contact, account: account, phone_number: "+551199999000#{index}") } }
  let(:campaign) do
    account.jrc_campaigns.create!(name: 'Synthetic cloud schedule', created_by: admin, inbox: inbox,
                                  delay_min_seconds: 60, delay_max_seconds: 60,
                                  audience_config: { recipient_selection_mode: 'include', recipient_selection_keys: contacts.first(2).map do |contact|
                                    "contact:#{contact.id}"
                                  end },
                                  sending_window: { start: '00:00', end: '23:59', days: (0..6).to_a, timezone: 'UTC' })
  end

  around { |example| travel_to(Time.utc(2026, 11, 26, 15)) { example.run } }

  before do
    inbox.channel.update!(message_templates: [{ 'name' => 'approved', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => [] }])
    campaign.steps.create!(kind: 'template', position: 0, template_name: 'approved', template_language: 'pt_BR')
    campaign.request_review!
    campaign.approve!(admin, campaign.review_digest)
  end

  it 'pauses a queued campaign on a refusal received after reservation without calling the provider' do
    JrcCampaigns::HealthProfile.create!(account: account, settings: { 'internal_guard' => true })
    first, second = JrcCampaigns::LaunchService.new(campaign).perform.recipients.order(:id).to_a
    step = campaign.steps.first
    service = described_class.new(recipient: second, step: step)
    allow(service).to receive(:last_check).and_wrap_original do |method, info|
      first.update!(metadata: first.metadata.merge('meta_error_code' => '131050'))
      first.deliveries.create!(step: step, inbox: inbox, status: 'failed', failed_at: Time.current)
      method.call(info)
    end
    expect(JrcCampaigns::TemplateRoute).not_to receive(:deliver)
    service.perform
    expect(service).to have_received(:last_check)
    expect(campaign.reload.status).to eq('paused')
    expect(campaign.last_error).to include('JRC bloqueou approved/pt_BR')
    expect(second.reload.status).to eq('queued')
  end

  it 'skips a queued contact blocked under the alternate Brazilian number during the last quality check' do
    recipient = JrcCampaigns::LaunchService.new(campaign).perform.recipients.first
    service = described_class.new(recipient: recipient, step: campaign.steps.first)
    allow(service).to receive(:last_check).and_wrap_original do |method, info|
      result = method.call(info)
      alternate = JrcCampaigns::Response.phone_forms(recipient.phone_number).excluding(recipient.phone_number).first
      account.jrc_campaign_blacklists.create!(phone_number: alternate, reason: 'Parar promoções')
      result
    end
    expect(JrcCampaigns::TemplateRoute).not_to receive(:deliver)
    service.perform
    expect(service).to have_received(:last_check)
    expect(recipient.reload.status).to eq('skipped')
    expect(recipient.deliveries.first.status).to eq('skipped')
  end
end
