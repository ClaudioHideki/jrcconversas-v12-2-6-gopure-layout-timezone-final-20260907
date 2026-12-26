require 'rails_helper'
require 'sidekiq/api'

# Only run in a disposable QA database with a dedicated Redis database and no real providers.
RSpec.describe JrcCampaigns::Recovery do
  self.use_transactional_tests = false

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
  end
  let(:list_id) { SecureRandom.uuid }
  let(:key) { "test:recipient-queue:#{list_id}" }

  before do
    unless Rails.env.test? && ActiveRecord::Base.connection.current_database.start_with?('campaign_recovery_')
      raise 'disposable test database required'
    end

    inbox.channel.update!(message_templates: [{ 'name' => 'approved', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => [] }])
  end

  def fixture(size = 1519)
    list = nil
    (0...size).step(500) do |start|
      rows = Array.new([500, size - start].min) { |i| { 'phone' => "+55119#{80_000_000 + start + i}" } }
      list = JrcCampaigns::ListImport.new(account, user, 'Synthetic', { id: list_id, offset: start, total: size }).receive(rows)
    end
    campaign = account.jrc_campaigns.create!(name: 'Synthetic', created_by: user, inbox: inbox, audience_type: 'sanitized_list',
                                             audience_config: { sanitized_list_id: list.id },
                                             sending_window: { start: '00:00', end: '23:59', days: (0..6).to_a, timezone: 'UTC' })
    campaign.steps.create!(kind: 'template', position: 0, template_name: 'approved', template_language: 'pt_BR')
    campaign.request_review!
    campaign.approve!(user, campaign.review_digest)
    campaign
  end

  def concurrent(count, &)
    Array.new(count) { Thread.new { ActiveRecord::Base.connection_pool.with_connection(&) } }.map(&:value)
  end

  def redis(*)
    Sidekiq.redis { |connection| connection.call(*) }
  end

  it 'restores a missing launch and ignores obsolete timestamps across monitor restarts' do
    campaign = fixture(501)
    campaign.update!(trigger_type: 'scheduled', scheduled_at: 2.days.from_now.change(sec: 0))
    campaign.request_review!
    campaign.approve!(user, campaign.review_digest)
    campaign.update!(status: 'scheduled')
    expect(campaign.approval_valid?).to be(true)
    monitor = JrcCampaigns::RecoveryJob.new
    monitor.send(:repair_launch, campaign, campaign.scheduled_at.to_i)
    JrcCampaigns::RecoveryJob.new.send(:repair_launch, campaign, campaign.scheduled_at.to_i)
    expect(campaign.events.where(event_type: 'launch_recovered').count).to eq(1)
    travel_to(campaign.scheduled_at + 2.minutes)
    JrcCampaigns::LaunchJob.perform_now(campaign.id, campaign.scheduled_at.to_i - 60)
    expect(campaign.executions).to be_empty
    expect { JrcCampaigns::ScheduleGuard.check!(campaign) }.not_to raise_error
    travel 20.minutes
    expect { JrcCampaigns::ScheduleGuard.check!(campaign) }.to raise_error(JrcCampaigns::ScheduleGuard::Closed)
  end

  it 'reproduces precommit invisibility and repairs a partial handoff once across two database sessions' do
    Sidekiq::Testing.disable!
    campaign = fixture
    step = campaign.steps.first
    execution = nil
    # Use the real Sidekiq adapter in a dedicated queue, interrupting the publisher after 1034 writes.
    queue = "qa_#{list_id}"
    adapter = ActiveJob::QueueAdapters::SidekiqAdapter.new
    JrcCampaigns::DispatchStepJob.queue_adapter = adapter
    allow_any_instance_of(JrcCampaigns::DispatchStepJob).to receive(:queue_adapter).and_return(adapter)
    allow(JrcCampaigns::DispatchStepJob).to receive(:queue_name).and_return(queue)
    writes = 0
    allow_any_instance_of(JrcCampaigns::WorkPublisher).to receive(:enqueue).and_wrap_original do |method, *args|
      writes += 1
      raise Redis::CannotConnectError if writes == 1035

      method.call(*args)
    end
    campaign.transaction do
      execution = JrcCampaigns::LaunchService.new(campaign).perform
      id = execution.recipients.first.id
      redis('SET', key, id, 'EX', 120)
      visible = concurrent(1) { JrcCampaigns::Recipient.exists?(redis('GET', key)) }
      expect(visible).to eq([false])
      expect(writes).to eq(0)
    end
    expect(concurrent(1) { JrcCampaigns::Recipient.exists?(redis('GET', key)) }).to eq([true])
    expect(writes).to eq(1035)
    ids = execution.recipients.order(:id).ids
    expect(ids.size).to eq(1519)
    execution.recipients.where(id: ids.first(1034)).update_all(status: 'sent', sent_at: Time.current)
    expect(JrcCampaigns::Progress.for(execution)).to include(processed: 1034, pending: 485, progress: 68.07)
    travel 5.minutes
    concurrent(2) { described_class.new(JrcCampaigns::Campaign.find(campaign.id), JrcCampaigns::PendingJobs.new).perform }
    expect(writes).to eq(1520)
    jobs = Sidekiq::ScheduledSet.new.select { |job| job.queue == queue } + Sidekiq::Queue.new(queue).to_a
    expect(jobs.map { |job| job.item['args'].first['arguments'].first }).to match_array(ids)
    recovered = campaign.events.where(event_type: 'step_requested').pluck(:recipient_id)
    expect(recovered).to match_array(ids.last(485))
    expect(recovered.intersection(ids.first(1034))).to be_empty
    expect(execution.recipients.where("metadata ? 'dispatch_recovery'").count).to eq(485)
    first = ids.last
    calls = Queue.new
    allow(JrcCampaigns::TemplateRoute).to receive(:deliver) do
      calls << :sent
      sleep 0.1
      'synthetic-accepted'
    end
    concurrent(2) { JrcCampaigns::DispatchStepJob.perform_now(first, step.id) }
    expect(calls.size).to eq(1)
    expect(execution.recipients.find(first).deliveries.count).to eq(1)
    2.times do
      JrcCampaigns::StatusTrackerService.call(external_id: 'synthetic-accepted', inbox: inbox, status: 'failed',
                                              errors: [{ 'code' => 131_050, 'title' => 'Opt-out' }])
    end
    expect(account.jrc_campaign_blacklists.where(phone_number: execution.recipients.find(first).phone_number).count).to eq(1)
    expect(WebMock).not_to have_requested(:post, /graph.facebook.com/)
    puts "Synthetic recovery: total=#{ids.size}, recovered=#{recovered.size}, duplicates=#{recovered.size - recovered.uniq.size}, step=#{step.id}"
  end
end
