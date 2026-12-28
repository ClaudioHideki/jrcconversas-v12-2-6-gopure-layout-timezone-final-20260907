require 'rails_helper'
require 'sidekiq/api'

RSpec.describe JrcCampaigns::Preflight do
  let(:campaign) { instance_double(JrcCampaigns::Campaign, ensure_approved!: true, scheduled_at: nil, whatsapp?: false) }
  let(:check) { described_class.new(campaign) }

  [false, 'false', '0', 0].each do |flag|
    it "recognizes active low workers with quiet=#{flag.inspect}" do
      allow(Sidekiq::ProcessSet).to receive(:new).and_return([{ 'queues' => ['low'], 'quiet' => flag }])
      expect(check.check!).to be(true)
    end
  end

  [true, 'true', '1', 1, nil, 'unknown'].each do |flag|
    it "requires a known active state for quiet=#{flag.inspect}" do
      allow(Sidekiq::ProcessSet).to receive(:new).and_return([{ 'queues' => ['low'], 'quiet' => flag }])
      expect { check.check! }.to raise_error(JrcCampaigns::ScheduleGuard::Closed, /worker/)
    end
  end

  it 'checks each worker and requires the low queue' do
    workers = []
    allow(Sidekiq::ProcessSet).to receive(:new).and_return(workers)
    expect { check.check! }.to raise_error(JrcCampaigns::ScheduleGuard::Closed)
    workers << { 'queues' => ['low'] } << { 'queues' => ['high'], 'quiet' => false }
    expect { check.check! }.to raise_error(JrcCampaigns::ScheduleGuard::Closed)
    workers << { 'queues' => %w[default low], 'quiet' => 'false' }
    expect(check.check!).to be(true)
  end

  it 'reports Redis failures separately' do
    allow(Sidekiq::ProcessSet).to receive(:new).and_raise(Redis::CannotConnectError)
    expect { check.check! }.to raise_error(JrcCampaigns::ScheduleGuard::Closed, /Redis/)
  end
end
