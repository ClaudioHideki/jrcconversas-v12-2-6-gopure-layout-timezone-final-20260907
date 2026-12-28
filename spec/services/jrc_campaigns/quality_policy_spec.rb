require 'rails_helper'

RSpec.describe JrcCampaigns::QualityPolicy do
  let(:account) { create(:account) }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
  end
  let(:profile) { JrcCampaigns::HealthProfile.create!(account: account) }
  let(:info) { { name: 'sale', lang_code: 'pt_BR' } }

  before do
    inbox.channel.update!(provider_config: { 'api_key' => 'synthetic', 'phone_number_id' => '123', 'business_account_id' => '456' })
    profile.configure!('monitor' => true, 'pause' => ['UNKNOWN'])
  end

  def observe(number, template, state = 'APPROVED', at: Time.current)
    sample = { 'at' => at.to_i, 'number' => number, 'phone_id' => '123', 'waba' => '456', 'status' => 'CONNECTED',
               'templates' => { 'sale/pt_BR' => template }, 'details' => { 'sale/pt_BR' => { 'status' => state } } }
    profile.record!(inbox, sample)
    described_class.new(profile.reload, inbox, info)
  end

  it 'distinguishes approval and quality on both axes' do
    expect(observe('GREEN', 'GREEN').reason).to be_nil
    expect(observe('GREEN', 'YELLOW')).to be_caution
    expect(observe('YELLOW', 'GREEN')).to be_caution
    expect(observe('GREEN', 'RED').reason).to include('sale/pt_BR')
    expect(observe('RED', 'GREEN').reason).to include('vermelho')
    expect(observe('UNKNOWN', 'GREEN').reason).to include('UNKNOWN')
    expect(observe('GREEN', 'UNKNOWN').reason).to include('UNKNOWN')
  end

  %w[PAUSED DISABLED PENDING REJECTED].each do |state|
    it "stops only the affected template on #{state}" do
      profile.configure!('monitor' => true)
      expect(observe('GREEN', 'GREEN', state).reason).to include(state)
      expect(described_class.new(profile, inbox, info.merge(name: 'other')).reason).to be_nil
    end
  end

  it 'does not roll back a critical reading on a late sample, and expires old data' do
    2.times { observe('RED', 'GREEN') }
    expect(observe('GREEN', 'GREEN', at: 1.minute.ago).reason).to include('vermelho')
    expect(profile.settings.fetch('notices').size).to eq(1)
    travel 31.minutes do
      expect(described_class.new(profile, inbox, info).reason).to include('desatualizados')
    end
  end

  it 'rejects foreign rules and persists inbox overrides' do
    profile.configure!('spacing' => 3, 'overrides' => { inbox.id.to_s => { 'spacing' => 9 } })
    expect(profile.reload.rules_for(inbox)['spacing']).to eq(9)
    expect { profile.configure!('overrides' => { '0' => { 'spacing' => 1 } }) }.to raise_error(ArgumentError)
    expect { profile.rules_for(create(:inbox)) }.to raise_error(ArgumentError)
  end

  it 'keeps the last red observation closed when an API outage follows it' do
    profile.configure!('monitor' => true)
    observe('RED', 'GREEN')
    profile.record!(inbox, { 'at' => Time.current.to_f, 'error' => true, 'number' => 'UNKNOWN', 'templates' => {} })
    expect(described_class.new(profile.reload, inbox, info).reason).to include('crítica')
  end

  it 'requires a current recognized tier when the official limit is enabled' do
    profile.configure!('monitor' => true, 'official' => true)
    expect(observe('GREEN', 'GREEN').reason).to include('Limite oficial')
    sample = profile.samples.fetch(inbox.id.to_s).first.merge('tier' => 'TIER_2K')
    profile.record!(inbox, sample)
    expect(described_class.new(profile.reload, inbox, info).reason).to be_nil
  end

  it 'uses webhook notifications as refresh signals and ignores the claimed color' do
    account.enable_features!('jrc_campaigns')
    observe('RED', 'GREEN')
    change = { field: 'phone_number_quality_update', value: { quality_rating: 'GREEN' } }
    event = { object: 'whatsapp_business_account', entry: [{ id: '456', changes: [change] }] }
    expect { Webhooks::WhatsappEventsJob.perform_now(event) }.to have_enqueued_job(JrcCampaigns::QualityJob).with(profile.id)
    expect(profile.reload.settings.fetch('notices').size).to eq(1)
    expect(described_class.new(profile, inbox, info).reason).to include('vermelho')
  end

  it 'runs the scheduled worker at the configured cadence and supports a forced refresh' do
    account.enable_features!('jrc_campaigns')
    profile.configure!('monitor' => true, 'idle_minutes' => 15)
    observe('GREEN', 'GREEN')
    root = "https://graph.facebook.com/#{Whatsapp::GraphApiVersion.current}"
    headers = { 'Content-Type' => 'application/json' }
    phone = stub_request(:get, "#{root}/123").with(query: { fields: 'quality_rating,status' })
    phone.to_return(body: { quality_rating: 'RED', status: 'CONNECTED' }.to_json, headers: headers)
    stub_request(:get, %r{graph.facebook.com/.*/456/message_templates}).to_return(body: { data: [] }.to_json, headers: headers)
    stub_request(:get, %r{graph.facebook.com/.*/456\?}).to_return(body: '{}', headers: headers)
    travel 10.minutes
    JrcCampaigns::QualityJob.perform_now
    expect(phone).not_to have_been_requested
    travel 5.minutes
    JrcCampaigns::QualityJob.perform_now
    expect(profile.reload.readings(inbox, info).first).to eq('RED')
    JrcCampaigns::QualityJob.perform_now(profile.id)
    expect(phone).to have_been_requested.once
    travel 6.seconds
    JrcCampaigns::QualityJob.perform_now(profile.id)
    expect(phone).to have_been_requested.twice
    expect(profile.reload.settings.fetch('notices').size).to eq(1)
  end

  it 'retains critical phone status during a template outage and backs off repeated failures' do
    monitor = JrcCampaigns::QualityMonitor.new(profile)
    allow(monitor).to receive(:read).and_return('quality_rating' => 'RED', 'status' => 'CONNECTED')
    allow(monitor).to receive(:templates).and_raise(Timeout::Error)
    2.times { monitor.refresh }
    expect(profile.reload.samples.fetch(inbox.id.to_s).size).to eq(1)
    expect(described_class.new(profile, inbox, info).reason).to include('vermelho')
    travel 61.seconds
    monitor.refresh
    travel 61.seconds
    monitor.refresh
    expect(profile.reload.samples.fetch(inbox.id.to_s).size).to eq(2)
    expect(profile.settings.fetch('notices').size).to eq(1)
  end

  it 'respects the provider retry window even when a manual or webhook refresh is requested' do
    root = "https://graph.facebook.com/#{Whatsapp::GraphApiVersion.current}"
    headers = { 'Content-Type' => 'application/json', 'Retry-After' => '600' }
    request = stub_request(:get, "#{root}/123").with(query: { fields: 'quality_rating,status' })
    request.to_return(status: 429, body: { error: { code: 4 } }.to_json, headers: headers)
    monitor = JrcCampaigns::QualityMonitor.new(profile)
    monitor.refresh
    travel 5.minutes
    monitor.refresh
    monitor.refresh(mode: :webhook)
    expect(request).to have_been_requested.once
    travel 6.minutes
    monitor.refresh
    expect(request).to have_been_requested.twice
  end

  it 'clears a green rating when the template query fails with an expired token' do
    root = "https://graph.facebook.com/#{Whatsapp::GraphApiVersion.current}"
    headers = { 'Content-Type' => 'application/json' }
    stub_request(:get, "#{root}/123").with(query: { fields: 'quality_rating,status' })
                                     .to_return(body: { quality_rating: 'GREEN', status: 'CONNECTED' }.to_json, headers: headers)
    stub_request(:get, %r{graph.facebook.com/.*/456/message_templates}).to_return(
      status: 401, body: { error: { code: 190 } }.to_json, headers: headers
    )
    JrcCampaigns::QualityMonitor.new(profile).refresh
    expect(profile.reload.samples.fetch(inbox.id.to_s).first).to include('number' => 'UNKNOWN', 'reason' => /Token/)
  end
end
