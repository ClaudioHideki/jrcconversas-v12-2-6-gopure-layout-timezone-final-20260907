require 'rails_helper'
require 'sidekiq/api'

# Only run in a disposable QA database with a dedicated Redis database and no real providers.
RSpec.describe JrcCampaigns::Recovery, type: :integration do # rubocop:disable RSpec/SpecFilePathFormat
  self.use_transactional_tests = false

  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:inbox) do
    phone = "+55119#{SecureRandom.random_number(10**8).to_s.rjust(8, '0')}"
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', phone_number: phone,
                              sync_templates: false, validate_provider_config: false).inbox
  end
  let(:list_id) { SecureRandom.uuid }
  let(:key) { "test:recipient-queue:#{list_id}" }

  before do
    unless Rails.env.test? && ActiveRecord::Base.connection.current_database.start_with?('campaign_recovery_')
      raise 'disposable test database required'
    end

    inbox.channel.update!(message_templates: [{ 'name' => 'approved', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => [] }])
  end

  def synthetic_list(size)
    import_id = SecureRandom.uuid
    list = nil
    (0...size).step(500) do |start|
      rows = Array.new([500, size - start].min) { |i| { 'phone' => "+55119#{80_000_000 + start + i}" } }
      if size <= JrcCampaigns::ListImport::SIZE
        list = JrcCampaigns::Sanitizer.new(account: account, user: user, name: 'Synthetic', entries: rows.map(&:symbolize_keys)).perform
        break
      end
      batch = { id: import_id, offset: start, total: size }
      list = JrcCampaigns::ListImport.new(account, user, 'Synthetic', batch).receive(rows)
    end
    list
  end

  def fixture(size = 1_519)
    list = synthetic_list(size)
    campaign = account.jrc_campaigns.create!(name: 'Synthetic', created_by: user, inbox: inbox, audience_type: 'sanitized_list',
                                             audience_config: { sanitized_list_id: list.id },
                                             sending_window: { start: '00:00', end: '23:59', days: (0..6).to_a, timezone: 'UTC' })
    campaign.steps.create!(kind: 'template', position: 0, template_name: 'approved', template_language: 'pt_BR')
    campaign.request_review!
    campaign.approve!(user, campaign.review_digest)
    campaign
  end

  def monitoring
    channel = inbox.channel
    config = channel.provider_config.merge('phone_number_id' => '80801', 'business_account_id' => '10101')
    channel.update!(provider_config: config)
    profile = JrcCampaigns::HealthProfile.create!(account: account)
    profile.configure!('monitor' => true, 'official' => true, 'pilot' => 2, 'batch' => 4,
                       'interval' => 5, 'reduction' => 50, 'portfolio' => 2000)
    profile
  end

  def observe(profile, number, color, status = 'APPROVED')
    profile.record!(inbox, {
                      'at' => Time.current.to_f, 'phone_id' => '80801', 'waba' => '10101', 'tier' => 'TIER_2K',
                      'number' => number, 'status' => 'CONNECTED', 'templates' => { 'approved/pt_BR' => color },
                      'details' => { 'approved/pt_BR' => { 'status' => status, 'category' => 'MARKETING' } }
                    })
  end

  it 'stops already queued marketing jobs on a red number and requires fresh readings to resume' do
    profile = monitoring
    observe(profile, 'GREEN', 'GREEN')
    campaign = fixture(1487)
    execution = JrcCampaigns::LaunchService.new(campaign).perform
    rows = execution.recipients.order(:id).limit(3).to_a
    step = campaign.steps.first
    allow(JrcCampaigns::TemplateRoute).to receive(:deliver).and_return("synthetic-#{list_id}")
    observe(profile, 'GREEN', 'GREEN')
    JrcCampaigns::DispatchStepJob.perform_now(rows.first.id, step.id)
    expect(rows.first.reload.error_message).to be_nil
    expect(campaign.reload.last_error).to be_nil
    expect(JrcCampaigns::TemplateRoute).to have_received(:deliver).once
    observe(profile, 'RED', 'GREEN')
    rows.drop(1).each { |row| JrcCampaigns::DispatchStepJob.perform_now(row.id, step.id) }
    expect(campaign.reload).to be_paused
    expect(JrcCampaigns::TemplateRoute).to have_received(:deliver).once
    expect { JrcCampaigns::QualityPolicy.check!(campaign) }.to raise_error(JrcCampaigns::ScheduleGuard::Closed)
    observe(profile, 'GREEN', 'GREEN')
    campaign.resume!
    expect(campaign.reload).not_to be_paused
  end

  it 'limits an approved unclassified pilot and rechecks a paused template after queueing' do
    profile = monitoring
    observe(profile, 'GREEN', 'UNKNOWN')
    campaign = fixture(5)
    rows = JrcCampaigns::LaunchService.new(campaign).perform.recipients.order(:id).to_a
    allow(JrcCampaigns::TemplateRoute).to receive(:deliver).and_return(*rows.map { |row| "synthetic-#{row.id}" })
    rows.first(3).each { |row| JrcCampaigns::DispatchStepJob.perform_now(row.id, campaign.steps.first.id) }
    expect(rows.first.reload.error_message).to be_nil
    expect(JrcCampaigns::TemplateRoute).to have_received(:deliver).twice
    expect(campaign.reload).to be_paused
    observe(profile, 'GREEN', 'RED', 'PAUSED')
    expect { JrcCampaigns::QualityPolicy.check!(campaign) }.to raise_error(JrcCampaigns::ScheduleGuard::Closed)
  end

  it 'imports ten thousand synthetic recipients across batches without sending' do
    expect(synthetic_list(10_000).entries.count).to eq(10_000)
  end

  it 'forecasts 1113 restricted out of 1487 and enforces rest without touching consent' do
    profile = monitoring
    observe(profile, 'GREEN', 'GREEN')
    past = fixture(1113)
    history = JrcCampaigns::LaunchService.new(past).perform.recipients
    history.find_each { |row| row.update!(status: 'failed', failed_at: Time.current, metadata: { meta_error_code: '131049' }) }
    campaign = fixture(1487)
    rows = JrcCampaigns::AudienceInsights.new(campaign).call.fetch(:rows)
    expect(rows.size).to eq(1487)
    expect(rows.count { |row| row[:recent_streak] == 1 }).to eq(1113)
    expect(JrcCampaigns::AudienceForecast.new(campaign, profile.settings, Time.current).eligible(rows).size).to eq(1487)
    profile.configure!(profile.settings.merge('progressive' => true))
    expect(JrcCampaigns::AudienceForecast.new(campaign, profile.settings, Time.current).eligible(rows).size).to eq(374)
    execution = JrcCampaigns::LaunchService.new(campaign).perform
    restricted = execution.recipients.find_by!(phone_number: history.first.phone_number)
    expect(JrcCampaigns::TemplateRoute).not_to receive(:deliver)
    JrcCampaigns::DispatchStepJob.perform_now(restricted.id, campaign.steps.first.id)
    expect(restricted.reload).to be_skipped
    expect(account.jrc_campaign_blacklists.count).to eq(0)
  end

  it 'reduces the next batch on yellow and stops queued work on template degradation' do
    profile = monitoring
    observe(profile, 'GREEN', 'GREEN')
    campaign = fixture(5)
    rows = JrcCampaigns::LaunchService.new(campaign).perform.recipients.order(:id).to_a
    step = campaign.steps.first
    allow(JrcCampaigns::TemplateRoute).to receive(:deliver).and_return(*rows.map { |row| "synthetic-#{row.id}" })
    JrcCampaigns::DispatchStepJob.perform_now(rows.first.id, step.id)
    observe(profile, 'YELLOW', 'GREEN')
    rows[1, 2].each { |row| JrcCampaigns::DispatchStepJob.perform_now(row.id, step.id) }
    expect(rows.third.reload.scheduled_at).to be > 5.minutes.from_now
    observe(profile, 'GREEN', 'RED', 'PAUSED')
    JrcCampaigns::DispatchStepJob.perform_now(rows.last.id, step.id)
    expect(campaign.reload).to be_paused
    expect(JrcCampaigns::TemplateRoute).to have_received(:deliver).twice
  end

  it 'pauses the next queued job when half of the initial adaptive batch fails' do
    profile = monitoring
    profile.configure!(profile.settings.merge('adaptive' => true, 'initial' => 2, 'failure_percent' => 50))
    observe(profile, 'GREEN', 'GREEN')
    campaign = fixture(5)
    rows = JrcCampaigns::LaunchService.new(campaign).perform.recipients.order(:id).to_a
    step = campaign.steps.first
    allow(JrcCampaigns::TemplateRoute).to receive(:deliver).and_return(*rows.map { |row| "batch-#{row.id}" })
    rows.first(2).each { |row| JrcCampaigns::DispatchStepJob.perform_now(row.id, step.id) }
    rows.first.deliveries.first.update!(status: 'failed', failed_at: Time.current)
    travel 6.minutes
    JrcCampaigns::DispatchStepJob.perform_now(rows.third.id, step.id)
    expect(campaign.reload).to be_paused
    expect(campaign.last_error).to include('Pausa preventiva')
    expect(JrcCampaigns::TemplateRoute).to have_received(:deliver).twice
  end

  def schedule_synthetic(at)
    campaign = fixture(2)
    campaign.update!(trigger_type: 'scheduled', scheduled_at: at)
    campaign.request_review!
    campaign.approve!(user, campaign.review_digest)
    campaign.launch!
    campaign
  end

  it 'selects the cadence for idle, upcoming and running campaigns by sender' do
    profile = monitoring
    observe(profile, 'GREEN', 'GREEN')
    cadence = -> { JrcCampaigns::QualityCadence.new(profile).minutes(inbox) }
    expect(cadence.call).to eq(30)
    scheduled = schedule_synthetic(30.minutes.from_now)
    expect(cadence.call).to eq(15)
    scheduled.pause!
    expect(cadence.call).to eq(30)
    JrcCampaigns::LaunchService.new(fixture(3)).perform
    expect(cadence.call).to eq(5)
  end

  it 'alerts once for five schedules, blocks approval and protects the paused campaign' do
    travel_to Time.zone.parse('2026-12-28 14:00 UTC')
    profile = monitoring
    observe(profile, 'GREEN', 'GREEN')
    scheduled = Array.new(5) { |i| schedule_synthetic((i + 1).hours.from_now) }
    draft = fixture(2)
    draft.request_review!
    observe(profile, 'RED', 'GREEN')
    2.times { JrcCampaigns::ScheduleRisk.new(profile).check }
    scheduled.each { |row| expect(row.events.where(event_type: 'schedule_risk').count).to eq(1) }
    expect { draft.approve!(user, draft.review_digest) }.to raise_error(ActiveRecord::RecordInvalid)
    scheduled.first.pause!
    expect { scheduled.first.resume! }.to raise_error(ActiveRecord::RecordInvalid)
    expect(scheduled.first.reload).to be_paused
  end

  it 'rechecks official portfolio capacity across inboxes and persists frequency caps across worker instances' do
    profile = monitoring
    observe(profile, 'GREEN', 'GREEN')
    campaign = fixture(3)
    rows = JrcCampaigns::LaunchService.new(campaign).perform.recipients.order(:id).to_a
    step = campaign.steps.first
    allow(JrcCampaigns::TemplateRoute).to receive(:deliver).and_return("synthetic-#{list_id}")
    JrcCampaigns::DispatchStepJob.perform_now(rows.first.id, step.id)
    verify_contact_windows(campaign, rows.first)
    profile.configure!(profile.settings.merge('portfolio' => 1))
    other = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', phone_number: '+15550000802',
                                      sync_templates: false, validate_provider_config: false).inbox
    other.channel.update!(provider_config: inbox.channel.provider_config.merge('phone_number_id' => '80802'))
    sample = profile.samples.fetch(inbox.id.to_s).first.merge('phone_id' => '80802')
    profile.record!(other, sample)
    usage = JrcCampaigns::TrafficGate.usage(campaign, 24.hours.ago)
    window = JrcCampaigns::PortfolioWindow.new(campaign, other, profile.reload, usage)
    expect(window.decision(rows.second.phone_number).first).to eq(:pause)
    expect(window.decision(rows.first.phone_number)).to be_nil
  end

  def verify_contact_windows(campaign, row)
    inputs = [{ phone: row.phone_number }, { phone: '+5511989999999' }]
    JrcCampaigns::TrafficGate::WINDOWS.each_key do |key|
      remaining = JrcCampaigns::AudienceForecast.new(campaign, { key => 1 }, Time.current).eligible(inputs)
      expect(remaining).to eq([inputs.last])
    end
  end

  def concurrent(count, &)
    Array.new(count) { Thread.new { ActiveRecord::Base.connection_pool.with_connection(&) } }.map(&:value)
  end

  def redis(*)
    Sidekiq.redis { |connection| connection.call(*) }
  end

  it 'serializes the final portfolio slot for two concurrent recipients' do
    campaign = fixture(2)
    rows = JrcCampaigns::LaunchService.new(campaign).perform.recipients.order(:id).to_a
    JrcCampaigns::HealthProfile.create!(account: account).configure!('portfolio' => 1)
    queue = Queue.new
    rows.each { |row| queue << row }
    results = concurrent(2) do
      row = queue.pop
      delivery = row.deliveries.create!(step: row.campaign.steps.first, inbox: row.inbox, status: 'sending')
      JrcCampaigns::TrafficGate.new(row, delivery, {}).reserve&.first
    end
    expect(results).to contain_exactly(nil, :pause)
  end

  it 'handles parallel campaigns, direct refusals and terminal restrictions independently', :aggregate_failures do
    campaigns = [fixture(501), fixture(501)]
    recipients = campaigns.map { |item| JrcCampaigns::LaunchService.new(item).perform.recipients.order(:id).limit(2).to_a }
    first, second = recipients
    codes = { first.first.phone_number => 131_050, first.last.phone_number => 131_049 }
    allow(JrcCampaigns::TemplateRoute).to receive(:deliver) do |_channel, phone, _template, proxy|
      proxy.capture_provider_response('error' => { 'code' => codes.fetch(phone), 'message' => "Synthetic #{codes.fetch(phone)}" })
      nil
    end
    jobs = Queue.new
    jobs << first.first << second.last
    concurrent(2) do
      row = jobs.pop
      JrcCampaigns::DispatchStepJob.perform_now(row.id, row.campaign.steps.first.id)
    end
    expect(account.jrc_campaign_blacklists.sole.phone_number).to eq(first.first.phone_number)
    expect(second.last.reload.error_message).to eq('Synthetic 131049')
    expect(second.last.metadata['meta_error_code']).to eq('131049')
    expect(first.first.reload).to be_failed
    second.each { |row| JrcCampaigns::DispatchStepJob.perform_now(row.id, row.campaign.steps.first.id) }
    expect(second.first.reload).to be_skipped
    expect(JrcCampaigns::TemplateRoute).to have_received(:deliver).twice
  end

  it 'enforces new stops on a 19h scheduled list before and after queue materialization' do
    travel_to Time.zone.parse('2026-12-28 14:00 UTC')
    campaign = fixture(1500)
    at = Time.find_zone!('America/Sao_Paulo').local(2026, 12, 29, 19)
    campaign.update!(trigger_type: 'scheduled', scheduled_at: at)
    campaign.request_review!
    campaign.approve!(user, campaign.review_digest)
    campaign.launch!
    numbers = campaign.review_snapshot.fetch('recipients').pluck('destination')
    JrcCampaigns::MarketingRefusal.record(account, numbers.first)
    travel_to at + 1.second
    stub_request(:get, %r{graph.facebook.com/.*/message_templates})
      .to_return(body: { data: inbox.channel.message_templates }.to_json, headers: { 'Content-Type' => 'application/json' })
    execution = JrcCampaigns::LaunchService.new(campaign).perform(expected_at: at)
    JrcCampaigns::MarketingRefusal.record(account, numbers.second)
    expect(execution.recipients.count).to eq(1500)
    allow(JrcCampaigns::TemplateRoute).to receive(:deliver).and_return("synthetic-safe-#{list_id}")
    execution.recipients.where(phone_number: numbers.take(3)).each do |recipient|
      JrcCampaigns::DispatchStepJob.perform_now(recipient.id, campaign.steps.first.id)
    end
    expect(execution.recipients.skipped.count).to eq(2)
    expect(JrcCampaigns::TemplateRoute).to have_received(:deliver).once
    expect(campaign.reload.approval_valid?).to be(true)
  end

  it 'separates nine missing refusals from 898 terminal marketing restrictions and isolates the account', :aggregate_failures do
    campaign = fixture(930)
    rows = JrcCampaigns::LaunchService.new(campaign).perform.recipients
    ids = rows.order(:id).ids
    # Set up historical rows without dispatch callbacks.
    rows.where(id: ids.first(32)).update_all(status: 'failed', failed_at: Time.current, metadata: { meta_error_code: '131050' }) # rubocop:disable Rails/SkipsModelValidations
    # Set up historical rows without dispatch callbacks.
    rows.where(id: ids.last(898)).update_all(status: 'failed', failed_at: Time.current, metadata: { meta_error_code: '131049' }) # rubocop:disable Rails/SkipsModelValidations
    rows.where(id: ids.first(23)).pluck(:phone_number).each { |phone| JrcCampaigns::MarketingRefusal.record(account, phone) }
    audit = JrcCampaigns::RefusalAudit.new(account)
    result = audit.preview
    expect(result).to include(historical: 32, missing: 9)
    expect { audit.apply!('stale') }.to raise_error(ArgumentError)
    expect { audit.apply!(result[:digest]) }.to change(account.jrc_campaign_blacklists, :count).by(9)
    expect(audit.preview[:missing]).to eq(0)
    expect(JrcCampaigns::RefusalAudit.new(create(:account)).preview[:historical]).to eq(0)
    insights = JrcCampaigns::AudienceInsights.new(campaign).call
    expect(insights[:rows].count { |row| row[:restrictions] == 1 }).to eq(898)
    expect(insights[:rows].last[:rest]).to eq([24, 48, 72, 168, 360])
    travel 5.minutes
    expect(described_class.new(campaign.reload, JrcCampaigns::PendingJobs.new).perform).to eq(0)
  end

  it 'pauses the affected campaign on the first unavailable header and resumes without duplicating' do
    campaign = fixture(594)
    execution = JrcCampaigns::LaunchService.new(campaign).perform
    step = campaign.steps.first
    allow(JrcCampaigns::TemplateRoute).to receive(:deliver).and_return("synthetic-resumed-#{list_id}")
    available = false
    allow(JrcCampaigns::TemplateConfiguration).to receive(:new).and_wrap_original do |original, *args, **kwargs|
      instance = original.call(*args, **kwargs)
      allow(instance).to receive(:payload).and_raise(JrcCampaigns::MediaGuard::Unavailable, 'Mídia indisponível') unless available
      instance
    end
    execution.recipients.limit(2).each { |recipient| JrcCampaigns::DispatchStepJob.perform_now(recipient.id, step.id) }
    expect(campaign.reload).to be_paused
    expect(execution.recipients.queued.count).to eq(594)
    expect(JrcCampaigns::TemplateRoute).not_to have_received(:deliver)
    expect(campaign.last_error).to include('Mídia')
    available = true
    campaign.resume!
    2.times { JrcCampaigns::DispatchStepJob.perform_now(execution.recipients.first.id, step.id) }
    expect(JrcCampaigns::TemplateRoute).to have_received(:deliver).once
  end

  it 'reconciles 1522 sanitized contacts with an opt-out after selection' do
    campaign = fixture(1522)
    numbers = campaign.review_snapshot.fetch('recipients').pluck('destination')
    campaign.update!(approved_digest: nil, approved_at: nil, approved_by: nil, approval_expires_at: nil)
    numbers.first(21).each { |phone| account.jrc_campaign_blacklists.create!(phone_number: phone) }
    entries = JrcCampaigns::AudienceResolver.new(campaign).entries
    confirmation = JrcCampaigns::AudienceConfirmation.for_entries(entries, campaign.delivery_channel)
    campaign.update!(audience_config: campaign.audience_config.merge('selection_confirmation' => confirmation))
    expect(campaign.estimated_recipients).to eq(1501)
    list = account.jrc_campaign_sanitized_lists.find(campaign.audience_config['sanitized_list_id'])
    sequence = JrcCampaigns::Sequence.create!(account: account, inbox: inbox, list: list, name: list_id, offers: [{}])
    sequence.responses.create!(account: account, phone: numbers.last, kind: 'stop', offer_index: 0, message_id: campaign.id)
    diff = JrcCampaigns::AudienceReview.new(campaign).open(nil)
    expect(diff).to include(previous: 1501, current: 1500, removed: 1, added: 0, reasons: include('Promoções recusadas.' => 1))
    expect(campaign.reload.estimated_recipients).to eq(1501)
    expect(JrcCampaigns::AudienceReview.new(campaign).open(diff[:token])).to be_nil
    expect(campaign.reload.estimated_recipients).to eq(1500)
    expect(campaign.review_snapshot.fetch('recipients').pluck('destination')).not_to include(numbers.last)
    campaign.approve!(user, campaign.review_digest)
    expect(campaign.approval_valid?).to be(true)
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

  def configure_queue(queue)
    adapter = ActiveJob::QueueAdapters::SidekiqAdapter.new
    JrcCampaigns::DispatchStepJob.queue_adapter = adapter
    allow(JrcCampaigns::DispatchStepJob).to receive(:new).and_wrap_original do |original, *args|
      original.call(*args).tap { |job| allow(job).to receive(:queue_adapter).and_return(adapter) }
    end
    allow(JrcCampaigns::DispatchStepJob).to receive(:queue_name).and_return(queue)
  end

  def interrupt_publisher(queue)
    configure_queue(queue)
    writes = 0
    allow(JrcCampaigns::WorkPublisher).to receive(:new).and_wrap_original do |original, event|
      publisher = original.call(event)
      allow(publisher).to receive(:enqueue).and_wrap_original do |method, *args|
        writes += 1
        raise Redis::CannotConnectError if writes == 1035

        method.call(*args)
      end
      publisher
    end
    -> { writes }
  end

  it 'reproduces precommit invisibility and repairs a partial handoff once across two database sessions', :aggregate_failures do
    Sidekiq::Testing.disable!
    campaign = fixture
    step = campaign.steps.first
    execution = nil
    # Use the real Sidekiq adapter in a dedicated queue, interrupting the publisher after 1034 writes.
    queue = "qa_#{list_id}"
    writes = interrupt_publisher(queue)
    campaign.transaction do
      execution = JrcCampaigns::LaunchService.new(campaign).perform
      id = execution.recipients.first.id
      redis('SET', key, id, 'EX', 120)
      visible = concurrent(1) { JrcCampaigns::Recipient.exists?(redis('GET', key)) }
      expect(visible).to eq([false])
      expect(writes.call).to eq(0)
    end
    expect(concurrent(1) { JrcCampaigns::Recipient.exists?(redis('GET', key)) }).to eq([true])
    expect(writes.call).to eq(1035)
    ids = execution.recipients.order(:id).ids
    expect(ids.size).to eq(1519)
    # Set up historical rows without dispatch callbacks.
    execution.recipients.where(id: ids.first(1034)).update_all(status: 'sent', sent_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    expect(JrcCampaigns::Progress.for(execution)).to include(processed: 1034, pending: 485, progress: 68.07)
    expect(described_class.new(campaign.reload, JrcCampaigns::PendingJobs.new).perform).to eq(0)
    travel 5.minutes
    concurrent(2) { described_class.new(JrcCampaigns::Campaign.find(campaign.id), JrcCampaigns::PendingJobs.new).perform }
    expect(writes.call).to eq(1520)
    expect(described_class.new(campaign.reload, JrcCampaigns::PendingJobs.new).perform).to eq(0)
    expect(writes.call).to eq(1520)
    jobs = Sidekiq::ScheduledSet.new.select { |job| job.queue == queue } + Sidekiq::Queue.new(queue).to_a
    expect(jobs.map { |job| job.item['args'].first['arguments'].first }).to match_array(ids)
    recovered = campaign.events.where(event_type: 'step_requested').pluck(:recipient_id)
    expect(recovered).to match_array(ids.last(485))
    expect(recovered.intersection(ids.first(1034))).to be_empty
    expect(execution.recipients.where("metadata ? 'dispatch_recovery'").count).to eq(485)
    first = ids.last
    external_id = "synthetic-accepted-#{list_id}"
    calls = Queue.new
    allow(JrcCampaigns::TemplateRoute).to receive(:deliver) do
      calls << :sent
      sleep 0.1
      external_id
    end
    concurrent(2) { JrcCampaigns::DispatchStepJob.perform_now(first, step.id) }
    expect(calls.size).to eq(1)
    expect(execution.recipients.find(first).deliveries.count).to eq(1)
    2.times do
      JrcCampaigns::StatusTrackerService.call(external_id: external_id, inbox: inbox, status: 'failed',
                                              errors: [{ 'code' => 131_050, 'title' => 'Opt-out' }])
    end
    expect(account.jrc_campaign_blacklists.where(phone_number: execution.recipients.find(first).phone_number).count).to eq(1)
    expect(WebMock).not_to have_requested(:post, /graph.facebook.com/)
    puts "Synthetic recovery: total=#{ids.size}, recovered=#{recovered.size}, duplicates=#{recovered.size - recovered.uniq.size}, step=#{step.id}"
  end
end
