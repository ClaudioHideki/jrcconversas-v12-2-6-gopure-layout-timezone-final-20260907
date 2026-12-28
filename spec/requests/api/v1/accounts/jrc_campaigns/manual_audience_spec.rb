require 'rails_helper'

RSpec.describe 'Campaign manual audience safety', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:headers) { admin.create_new_auth_token }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:base) { "/api/v1/accounts/#{account.id}/jrc_campaigns/campaigns" }
  let(:size) { 5 }
  let(:register_consents) { true }
  let(:contacts) do
    now = Time.current
    rows = Array.new(size) do |index|
      { account_id: account.id, name: "Synthetic #{index}", phone_number: "+551199#{format('%07d', index)}", created_at: now, updated_at: now }
    end
    # Synthetic bulk fixture; avoid firing contact callbacks for each row.
    ids = Contact.insert_all!(rows, returning: %w[id]).rows.flatten # rubocop:disable Rails/SkipsModelValidations
    if register_consents
      JrcCampaigns::Consent.insert_all!(rows.map do |row| # rubocop:disable Rails/SkipsModelValidations
        row.except(:name).merge(recorded_by_id: admin.id, purpose: 'whatsapp_campaigns', evidence: 'Synthetic explicit consent', granted_at: now)
      end)
    end
    account.contacts.where(id: ids).order(:id).to_a
  end
  let(:keys) { contacts.first(4).map { |contact| "contact:#{contact.id}" } }
  let(:selection) { { 'recipient_selection_mode' => 'include', 'recipient_selection_keys' => keys } }
  let(:attributes) do
    {
      name: 'Only selected recipients', inbox_id: inbox.id, audience_type: 'all_contacts', audience_config: selection,
      sending_window: { start: '00:00', end: '23:59', days: (0..6).to_a, timezone: 'UTC' },
      delay_min_seconds: 0, delay_max_seconds: 0,
      steps_attributes: [{ kind: 'template', position: 0, template_name: 'approved', template_language: 'pt_BR', template_params: {} }]
    }
  end
  let(:confirmation) { preview_confirmation }
  let(:campaign) { create_campaign }

  def preview_confirmation
    post "#{base}/audience_preview", params: { campaign: attributes }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    response.parsed_body.fetch('selection_confirmation')
  end

  def create_campaign
    config = selection.merge('selection_confirmation' => confirmation)
    post base, params: { campaign: attributes.merge(audience_config: config) }, headers: headers, as: :json
    expect(response).to have_http_status(:created)
    JrcCampaigns::Campaign.find(response.parsed_body.fetch('id'))
  end

  around do |example|
    travel_to(Time.utc(2026, 11, 25, 15)) { example.run }
  end

  before do
    account.enable_features!('jrc_campaigns')
    inbox
    channel.update!(message_templates: [{ 'name' => 'approved', 'language' => 'pt_BR', 'status' => 'APPROVED',
                                          'components' => [{ 'type' => 'BODY', 'text' => 'Synthetic' }] }])
  end

  def open_review(token = nil)
    post "#{base}/#{campaign.id}/request_review", params: { audience_token: token }, headers: headers, as: :json
    response.parsed_body
  end

  it 'pauses before launch, resumes only for a future date and invalidates edited schedules' do
    campaign.update!(trigger_type: 'scheduled', scheduled_at: 1.day.from_now)
    campaign.request_review!
    campaign.approve!(admin, campaign.review_digest)
    campaign.launch!
    campaign.pause!
    JrcCampaigns::LaunchJob.perform_now(campaign.id, campaign.scheduled_at.to_i)
    expect(campaign.reload).to be_paused
    campaign.resume!
    expect(campaign.reload).to be_scheduled
    campaign.pause!
    patch "#{base}/#{campaign.id}", params: { campaign: { scheduled_at: 2.days.from_now.iso8601 } }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(campaign.reload).to be_draft
    expect(campaign.approved_digest).to be_nil
    expect(campaign.latest_execution).to be_nil
  end

  it 'compares instants with different offsets and rejects a different time' do
    service = JrcCampaigns::ApprovalService.new(campaign)
    reference = service.send(:comparable, 'scheduled_at' => '2026-12-29T22:00:00Z')
    expect(service.send(:comparable, 'scheduled_at' => '2026-12-29T19:00:00-03:00')).to eq(reference)
    expect(service.send(:comparable, 'scheduled_at' => '2026-12-29T19:00:00Z')).not_to eq(reference)
  end

  it 'protects quality settings and keeps provider credentials private' do
    url = "/api/v1/accounts/#{account.id}/jrc_campaigns/health"
    patch url, params: { settings: { monitor: true, pause: ['RED'], portfolio: 2000 } }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['settings']).to include('portfolio' => 2000)
    agent = create(:user, account: account, role: :agent)
    get url, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:forbidden)
    patch url, params: { settings: { batch: 1 } }, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'records both quality dimensions and notifies on change only' do
    profile = JrcCampaigns::HealthProfile.create!(account: account)
    inbox.channel.update!(provider_config: inbox.channel.provider_config.merge('business_account_id' => '456'))
    monitor = JrcCampaigns::QualityMonitor.new(profile)
    row = { 'name' => 'approved', 'language' => 'pt_BR', 'status' => 'APPROVED', 'quality_score' => { 'score' => 'RED' } }
    allow(monitor).to receive(:read) { |_id, suffix, _params| suffix.empty? ? { 'quality_rating' => 'YELLOW' } : { 'data' => [row] } }
    expect(JrcCampaigns::QualityMonitor).to receive(:alert).with(account).once
    2.times { monitor.refresh }
    expect(profile.readings(inbox, name: 'approved', lang_code: 'pt_BR')).to eq(%w[YELLOW RED])
    expect(profile.reload.settings.fetch('notices').size).to eq(1)
    profile.configure!('monitor' => true)
    expect(profile.reload.settings.fetch('notices').size).to eq(1)
    travel 31.minutes
    expect(profile.readings(inbox, {})).to eq(['UNKNOWN'])
    expect { profile.record!(create(:inbox), {}) }.to raise_error(ArgumentError)
  end

  it 'uses numeric Graph IDs with authenticated requests, follows cursors and protects concurrent refreshes' do
    profile = JrcCampaigns::HealthProfile.create!(account: account)
    channel.update!(provider_config: { 'api_key' => 'synthetic', 'phone_number_id' => '123', 'business_account_id' => '456' })
    root = "https://graph.facebook.com/#{Whatsapp::GraphApiVersion.current}"
    json = { 'Content-Type' => 'application/json' }
    number = stub_request(:get, "#{root}/123").with(query: { fields: 'quality_rating,status' }, headers: { 'Authorization' => 'Bearer synthetic' })
    number.to_return(body: { quality_rating: 'GREEN', status: 'CONNECTED' }.to_json, headers: json)
    endpoint = "#{root}/456/message_templates"
    query = { fields: 'name,language,quality_score,status,category', limit: '100' }
    page = { data: [], paging: { next: 'ignored', cursors: { after: 'cursor' } } }
    stub_request(:get, endpoint).with(query: query).to_return(body: page.to_json, headers: json)
    row = { name: 'approved', language: 'pt_BR', status: 'APPROVED', quality_score: { score: 'RED' } }
    stub_request(:get, endpoint).with(query: query.merge(after: 'cursor')).to_return(body: { data: [row] }.to_json, headers: json)
    stale = JrcCampaigns::HealthProfile.find(profile.id)
    tier = stub_request(:get, "#{root}/456").with(query: { fields: 'whatsapp_business_manager_messaging_limit' })
    tier.to_return(body: { whatsapp_business_manager_messaging_limit: 'TIER_2K' }.to_json, headers: json)
    expect(JrcCampaigns::QualityMonitor).to receive(:alert).once.and_call_original
    [profile, stale].each { |record| JrcCampaigns::QualityMonitor.new(record).refresh }
    expect(profile.tier(inbox.reload)).to eq('TIER_2K')
    expect(profile.readings(inbox.reload, name: 'approved', lang_code: 'pt_BR')).to eq(%w[GREEN RED])
  end

  it 'routes only subscribed WABA changes to a fresh authenticated sync' do
    profile = JrcCampaigns::HealthProfile.create!(account: account, settings: { 'monitor' => true })
    channel.update!(provider_config: { 'api_key' => 'synthetic', 'phone_number_id' => '123', 'business_account_id' => '456' })
    event = { object: 'whatsapp_business_account', entry: [{ id: '999', changes: [{ field: 'phone_number_quality_update' }] }] }
    expect(JrcCampaigns::QualityJob).to receive(:perform_later).once.with(profile.id)
    Webhooks::WhatsappEventsJob.perform_now(event)
    event[:entry].first[:id] = '456'
    Webhooks::WhatsappEventsJob.perform_now(event)
  end

  it 'persists a single early warning for a scheduled campaign with unknown quality' do
    campaign.update!(trigger_type: 'scheduled', scheduled_at: 6.hours.from_now, status: 'scheduled')
    profile = JrcCampaigns::HealthProfile.create!(account: account)
    2.times { JrcCampaigns::ScheduleRisk.new(profile).check }
    expect(campaign.events.where(event_type: 'schedule_risk').count).to eq(1)
  end

  it 'retains daily history beyond 96 points and expires readings older than 90 days' do
    profile = JrcCampaigns::HealthProfile.new(account: account)
    rows = Array.new(150) { |i| { 'at' => (Time.current - i.hours).to_i } }
    kept = profile.retained(rows + [{ 'at' => 60.days.ago.to_i }, { 'at' => 91.days.ago.to_i }])
    expect(kept.size).to be > 96
    expect(kept.last['at']).to be_between(61.days.ago.to_i, 59.days.ago.to_i)
  end

  it 'shares reservations across WABAs only within a mapped portfolio and defaults to the account' do
    campaign.request_review!
    campaign.approve!(admin, campaign.review_digest)
    first, second = JrcCampaigns::LaunchService.new(campaign).perform.recipients.order(:id)
    other = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    box = create(:inbox, account: account, channel: other)
    [inbox.channel, other].each_with_index do |sender, index|
      sender.update!(provider_config: sender.provider_config.merge('business_account_id' => (100 + index).to_s))
    end
    first.update!(inbox: box)
    first.deliveries.create!(step: campaign.steps.first, inbox: box, status: 'sent', sent_at: Time.current)
    pending = second.deliveries.create!(step: campaign.steps.first, inbox: inbox, status: 'sending')
    JrcCampaigns::HealthProfile.create!(account: account).configure!('portfolio' => 1)
    reserve = -> { JrcCampaigns::TrafficGate.new(second.reload, pending, {}).reserve }
    mapping = { '100' => 'shared', '101' => 'shared' }
    [nil, 'invalid', { account.id => mapping }.to_json, { account.id + 1 => mapping }.to_json].each do |value|
      with_modified_env(JRC_CAMPAIGN_PORTFOLIOS: value) { expect(reserve.call.first).to eq(:pause) }
    end
    mapping['101'] = 'separate'
    with_modified_env(JRC_CAMPAIGN_PORTFOLIOS: { account.id => mapping }.to_json) { expect(reserve.call).to be_nil }
  end

  it 'serializes recipient frequency, portfolio caps and paced batches', :aggregate_failures do
    campaign.request_review!
    campaign.approve!(admin, campaign.review_digest)
    first, second = JrcCampaigns::LaunchService.new(campaign).perform.recipients.order(:id)
    profile = JrcCampaigns::HealthProfile.create!(account: account)
    profile.configure!('portfolio' => 1)
    gate = lambda do |row|
      delivery = row.deliveries.create!(step: campaign.steps.first, inbox: inbox, status: 'sending')
      JrcCampaigns::TrafficGate.new(row, delivery, {})
    end
    expect(gate.call(first).reserve).to be_nil
    other = gate.call(second)
    expect(other.reserve.first).to eq(:pause)
    profile.configure!('batch' => 1, 'interval' => 5)
    expect(other.reserve.first).to eq(:wait)
    profile.configure!('pause' => ['UNKNOWN'])
    expect(other.reserve.first).to eq(:pause)
    profile.configure!('official' => true, 'monitor' => true)
    expect(other.reserve.first).to eq(:pause)
    profile.configure!('batch' => 1, 'interval' => 5, 'failure_percent' => 50)
    first.deliveries.first.update!(status: 'failed', failed_at: Time.current)
    expect(other.reserve.last).to include('Pausa preventiva')
    first.deliveries.first.update!(status: 'sent', sent_at: 6.days.ago)
    profile.configure!('weekly' => 1)
    second.update!(phone_number: JrcCampaigns::Response.phone_forms(first.phone_number).first)
    expect(other.reserve.first).to eq(:skip)
    first.deliveries.first.update!(sent_at: 20.days.ago)
    expect(other.reserve).to be_nil
    profile.configure!('monthly' => 1)
    expect(other.reserve.first).to eq(:skip)
    first.deliveries.first.update!(sent_at: Time.current)
    profile.configure!('frequency' => 1)
    second.update!(phone_number: JrcCampaigns::Response.phone_forms(first.phone_number).first)
    expect(other.reserve.first).to eq(:skip)
    first.update!(failed_at: Time.current, metadata: { 'meta_error_code' => '131049' })
    profile.configure!('progressive' => true)
    expect(other.reserve.last).to include('24h')
  end

  it 'requires an explicit fresh confirmation and keeps the manual selection' do
    campaign
    contacts.first.update!(blocked: true)
    changes = open_review.fetch('audience_change')
    expect(changes).to include('previous' => 4, 'current' => 3, 'removed' => 1, 'added' => 0)
    expect(campaign.reload.estimated_recipients).to eq(4)
    contacts.second.update!(blocked: true)
    fresh = open_review(changes['token']).fetch('audience_change')
    expect(fresh['current']).to eq(2)
    expect(open_review(fresh['token']).fetch('review_snapshot')['recipients'].size).to eq(2)
    expect(campaign.reload.audience_config).to include(selection)
    contacts.first.update!(blocked: false)
    expect { campaign.approve!(admin, campaign.review_digest) }.to raise_error(ActiveRecord::RecordInvalid, /público/)
    expect(open_review.fetch('audience_change')).to include('added' => 1, 'removed' => 0)
  end

  it 'detects a replacement even at equal counts and refuses an empty selection' do
    campaign
    contacts.first.update!(phone_number: '+5511999898888')
    expect(open_review.fetch('audience_change')).to include('removed' => 1, 'added' => 1)
    contacts.each { |contact| contact.update!(blocked: true) }
    expect(open_review.fetch('audience_change')).to include('current' => 0, 'token' => nil)
    expect(campaign.reload.review_digest).to be_nil
  end

  it 'skips unknown results and existing jobs during recovery and respects pause and cancellation' do
    campaign.request_review!
    campaign.approve!(admin, campaign.review_digest)
    execution = JrcCampaigns::LaunchService.new(campaign).perform
    first, second, third, fourth = execution.recipients.order(:id)
    step = campaign.steps.first
    first.deliveries.create!(step: step, inbox: inbox, status: 'unknown')
    second.deliveries.create!(step: step, inbox: inbox, status: 'sending')
    jobs = instance_double(JrcCampaigns::PendingJobs)
    allow(jobs).to receive(:include?) { |_, id, _| id == third.id }
    travel 3.minutes
    recovery = JrcCampaigns::Recovery.new(campaign, jobs)
    expect(recovery.perform).to eq(1)
    expect(campaign.events.where(event_type: 'step_requested').pluck(:recipient_id)).to eq([fourth.id])
    campaign.pause!
    expect(recovery.perform).to be_nil
    campaign.cancel!
    expect(recovery.perform).to be_nil
  end

  it 'does not invent identities for a legacy digest with no snapshot' do
    campaign.update!(metadata: {})
    contacts.first.update!(blocked: true)
    change = open_review.fetch('audience_change')
    expect(change).to include('previous' => 4, 'current' => 3, 'removed' => nil, 'added' => nil)
    expect(open_review('invalid').fetch('audience_change')['current']).to eq(3)
    expect(campaign.reload.estimated_recipients).to eq(4)
  end

  it 'leaves an approved scheduled audience unchanged on open' do
    campaign.update!(trigger_type: 'scheduled', scheduled_at: 1.day.from_now)
    campaign.request_review!
    campaign.approve!(admin, campaign.review_digest)
    campaign.launch!
    saved = campaign.reload.attributes
    contacts.first.update!(blocked: true)
    expect(open_review.fetch('audience_change')).to include('token' => nil)
    expect(campaign.reload.attributes).to eq(saved)
  end

  context 'with 511 eligible consenting contacts' do
    let(:size) { 511 }

    it 'creates, reopens, approves, queues and dispatches exactly four, excluding the other 507', :aggregate_failures do
      approved_ids = contacts.first(4).map(&:id)
      consent_records = JrcCampaigns::Consent.where(account: account).order(:id).map(&:attributes)
      get "#{base}/#{campaign.id}", headers: headers
      expect(response.parsed_body).to include('estimated_recipients' => 4, 'audience_type' => 'all_contacts')
      expect(response.parsed_body.dig('audience_config', 'recipient_selection_keys')).to eq(keys)
      post "#{base}/#{campaign.id}/request_review", headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig('review_snapshot', 'recipients').map { |row| row['contact_id'] }).to eq(approved_ids)
      post "#{base}/#{campaign.id}/approve", params: { digest: campaign.reload.review_digest }, headers: headers, as: :json
      expect(response).to have_http_status(:ok)
      clear_enqueued_jobs
      post "#{base}/#{campaign.id}/launch", headers: headers
      expect(response).to have_http_status(:ok)
      execution = JrcCampaigns::LaunchService.new(campaign.reload).perform
      expect(execution.total_count).to eq(4)
      expect(execution.recipients.pluck(:contact_id)).to match_array(approved_ids)
      dispatches = enqueued_jobs.select { |job| job[:job] == JrcCampaigns::DispatchStepJob }
      expect(dispatches.map { |job| job[:args].first }).to match_array(execution.recipients.pluck(:id))
      dispatched_numbers = []
      request = stub_request(:post, %r{https://graph.facebook.com/.*/messages}).to_return do |req|
        destination = JSON.parse(req.body).fetch('to')
        dispatched_numbers << destination.delete_prefix('+')
        { status: 200, headers: { 'Content-Type' => 'application/json' }, body: { messages: [{ id: "wamid.synthetic.#{destination}" }] }.to_json }
      end
      execution.recipients.reload.each { |recipient| JrcCampaigns::DispatchStepService.new(recipient: recipient, step: campaign.steps.first).perform }
      expect(execution.recipients.reload.pluck(:status)).to eq(%w[sent sent sent sent]), execution.recipients.pluck(:error_message).inspect
      expect(request).to have_been_requested.times(4)
      expect(dispatched_numbers).to match_array(contacts.first(4).map { |contact| contact.phone_number.delete_prefix('+') })
      expect(campaign.recipients.where.not(contact_id: approved_ids)).to be_empty
      expect(JrcCampaigns::Consent.where(account: account).order(:id).map(&:attributes)).to eq(consent_records)
    end
  end

  it 'rejects first creation if all_contacts overwrites the four-person selection after preview' do
    proof = confirmation
    broadened = { recipient_selection_mode: 'exclude', recipient_selection_keys: [], selection_confirmation: proof }
    expect do
      post base, params: { campaign: attributes.merge(audience_config: broadened) }, headers: headers, as: :json
    end.not_to change(JrcCampaigns::Campaign, :count)
    expect(response).to have_http_status(:unprocessable_entity)
  end

  context 'with 511 contacts and no consent registration' do
    let(:size) { 511 }
    let(:register_consents) { false }

    it 'still queues and dispatches only the four manually selected recipients' do
      expected = contacts.first(4).map(&:phone_number)
      campaign.request_review!
      campaign.approve!(admin, campaign.review_digest)
      execution = JrcCampaigns::LaunchService.new(campaign).perform
      expect(execution.total_count).to eq(4)
      expect(execution.recipients.pluck(:phone_number)).to match_array(expected)
      sent_to = []
      request = stub_request(:post, %r{https://graph.facebook.com/.*/messages}).to_return do |req|
        destination = JSON.parse(req.body).fetch('to')
        sent_to << "+#{destination.delete_prefix('+')}"
        { status: 200, headers: { 'Content-Type' => 'application/json' }, body: { messages: [{ id: "wamid.synthetic.#{destination}" }] }.to_json }
      end
      execution.recipients.reload.each { |recipient| JrcCampaigns::DispatchStepService.new(recipient: recipient, step: campaign.steps.first).perform }
      expect(sent_to).to match_array(expected)
      expect(request).to have_been_requested.times(4)
      expect(execution.recipients.reload.pluck(:status)).to eq(%w[sent sent sent sent])
      expect(JrcCampaigns::Consent.where(account: account)).to be_empty
    end
  end

  it 'rejects updates that broaden the audience or remove its confirmation' do
    id = campaign.id
    [selection.merge('recipient_selection_keys' => []), { recipient_selection_mode: 'exclude', recipient_selection_keys: [] }].each do |config|
      patch "#{base}/#{id}", params: { campaign: { audience_config: config } }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end
    expect(campaign.reload.audience_config['recipient_selection_keys']).to eq(keys)
  end

  it 'rejects review and launch when persisted selection diverges from its preview confirmation' do
    config = campaign.audience_config.merge('recipient_selection_mode' => 'exclude', 'recipient_selection_keys' => [])
    # Simulate corrupted persisted selection, bypassing normal validation deliberately.
    campaign.update_columns(audience_config: config) # rubocop:disable Rails/SkipsModelValidations
    post "#{base}/#{campaign.id}/request_review", headers: headers
    expect(response).to have_http_status(:unprocessable_entity)
    expect { JrcCampaigns::LaunchService.new(campaign.reload).perform }.to raise_error(ActiveRecord::RecordInvalid)
    expect(campaign.executions).to be_empty
  end

  it 'never dispatches a queued recipient that is not in the approved four-person snapshot' do
    campaign.request_review!
    campaign.approve!(admin, campaign.review_digest)
    execution = JrcCampaigns::LaunchService.new(campaign).perform
    outsider = contacts.last
    recipient = execution.recipients.create!(campaign: campaign, contact: outsider, inbox: inbox, destination: outsider.phone_number,
                                             phone_number: outsider.phone_number)
    JrcCampaigns::DispatchStepService.new(recipient: recipient, step: campaign.steps.first).perform
    expect(recipient.reload).to be_skipped
    expect(recipient.error_message).to include('diverge')
    expect(WebMock).not_to have_requested(:post, /graph.facebook.com/)
  end

  it 'rejects a confirmation and selection copied from another account' do
    foreign = create(:contact)
    config = selection.merge('selection_confirmation' => confirmation, 'recipient_selection_keys' => ["contact:#{foreign.id}"])
    post base, params: { campaign: attributes.merge(audience_config: config) }, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(JrcCampaigns::Consent.where(account: account).count).to eq(5)
  end

  it 'allows an explicit select-all with its own matching confirmation' do
    contacts
    attributes[:audience_config] = { 'recipient_selection_mode' => 'exclude', 'recipient_selection_keys' => [] }
    attributes[:audience_config]['selection_confirmation'] = confirmation
    post base, params: { campaign: attributes }, headers: headers, as: :json
    expect(response).to have_http_status(:created)
    record = JrcCampaigns::Campaign.find(response.parsed_body.fetch('id'))
    record.request_review!
    expect(record.review_snapshot['recipients'].size).to eq(5)
  end

  it 'never treats deselect-all as a request to use the entire source' do
    selection['recipient_selection_keys'] = []
    record = campaign
    expect(record.estimated_recipients).to eq(0)
    expect { record.request_review! }.to raise_error(ActiveRecord::RecordInvalid)
    expect { record.launch! }.to raise_error(ActiveRecord::RecordInvalid)
    expect(record.recipients).to be_empty
  end

  it 'keeps selection flags when searching and paging the available audience' do
    2.times do |page|
      post "#{base}/audience_preview", params: { campaign: attributes, include_recipients: true, recipient_page: page + 1,
                                                 recipient_per_page: 3, recipient_search: 'Synthetic' }, headers: headers, as: :json
      data = response.parsed_body
      expect(data['estimated_recipients']).to eq(4)
      expect(data.dig('recipient_pagination', 'total')).to eq(5)
      data['recipients'].each { |row| expect(row['selected']).to eq(keys.include?(row['selection_key'])) }
    end
  end

  it 'rejects approval and queue creation after selection changes outside the approved review' do
    campaign.request_review!
    proof = campaign.review_digest
    # Simulate corrupted persisted selection, bypassing normal validation deliberately.
    campaign.update_columns(audience_config: campaign.audience_config.merge('recipient_selection_keys' => [])) # rubocop:disable Rails/SkipsModelValidations
    post "#{base}/#{campaign.id}/approve", params: { digest: proof }, headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    clear_enqueued_jobs
    post "#{base}/#{campaign.id}/launch", headers: headers
    expect(response).to have_http_status(:unprocessable_entity)
    expect(enqueued_jobs.select { |job| job[:job] == JrcCampaigns::LaunchJob }).to be_empty
  end
end
