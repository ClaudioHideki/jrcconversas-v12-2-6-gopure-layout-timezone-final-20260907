require 'rails_helper'

RSpec.describe JrcCampaigns::ListImport do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:id) { SecureRandom.uuid }

  def upload(offset, total = 10_000, actor = user)
    described_class.new(account, actor, 'Test', { id: id, offset: offset, total: total })
  end

  def rows(offset)
    Array.new(500) do |i|
      { 'phone' => "+55119#{80_000_000 + offset + i}", 'excel_variables' => { 'v1' => "Name #{offset + i}" } }
    end
  end

  it 'publishes one complete list and previews 10,000 contacts without per-recipient queries' do
    19.times do |i|
      expect(upload(i * 500).receive(rows(i * 500))).to eq(received: (i + 1) * 500)
    end
    expect(account.jrc_campaign_sanitized_lists).to be_empty
    list = upload(9500).receive(rows(9500))
    expect(list.entries.count).to eq(10_000)
    expect(list.entries.last.metadata.dig('excel_variables', 'v1')).to eq('Name 9999')
    campaign = account.jrc_campaigns.new(audience_type: 'sanitized_list', delivery_channel: 'whatsapp',
                                         audience_config: { sanitized_list_id: list.id })
    queries = 0
    ActiveSupport::Notifications.subscribed(->(*) { queries += 1 }, 'sql.active_record') do
      expect(JrcCampaigns::AudienceResolver.new(campaign).preview[:estimated_recipients]).to eq(10_000)
    end
    expect(queries).to be < 100
    verify_launch(list)
  end

  def verify_launch(list)
    inbox = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    inbox.channel.update!(message_templates: [{ 'name' => 'approved', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => [] }])
    campaign = account.jrc_campaigns.create!(name: 'Batch', created_by: user, inbox: inbox,
                                             audience_type: 'sanitized_list', audience_config: { sanitized_list_id: list.id },
                                             sending_window: { start: '00:00', end: '23:59', days: (0..6).to_a, timezone: 'UTC' })
    campaign.steps.create!(kind: 'template', position: 0, template_name: 'approved', template_language: 'pt_BR')
    campaign.request_review!
    campaign.approve!(user, campaign.review_digest)
    verify_queue(campaign)
  end

  def verify_queue(campaign)
    queued = capture_jobs
    execution = JrcCampaigns::LaunchService.new(campaign).perform
    expect(execution.recipients.count).to eq(10_000)
    expect(queued).to eq(execution.recipients.order(:id).ids)
    expect(execution.recipients.last.metadata.dig('excel_variables', 'v1')).to eq('Name 9999')
  end

  def capture_jobs
    queued = []
    job = double
    allow(JrcCampaigns::DispatchStepJob).to receive(:set).and_return(job)
    allow(job).to receive(:perform_later) { |recipient_id, _| queued << recipient_id }
    queued
  end

  it 'rejects missing parts, oversized lists and cross-user access' do
    expect { upload(0, 10_001).receive(rows(0)) }.to raise_error(described_class::Invalid)
    expect { upload(500, 501).receive(rows(0).first(1)) }.to raise_error(described_class::Invalid)
    upload(0, 501).receive(rows(0))
    other = create(:user, account: account)
    expect { upload(500, 501, other).receive(rows(0).first(1)) }.to raise_error(described_class::Invalid)
    expect(upload(500, 501).receive(rows(0).first(1)).stats['duplicate']).to eq(1)
  end
end
