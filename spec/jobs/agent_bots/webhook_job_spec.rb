require 'rails_helper'

RSpec.describe AgentBots::WebhookJob do
  # External delivery checks require committed fixtures. The provider is stubbed below.
  self.use_transactional_tests = false

  include ActiveJob::TestHelper

  subject(:job) { described_class.perform_later(url, payload, webhook_type, **provenance) }

  let(:url) { 'https://test.com' }
  let(:payload) { { name: 'test' } }
  let(:webhook_type) { :agent_bot_webhook }
  let(:retryable_error) { Webhooks::Trigger::RetryableError.new(status: 500, message: '500 Internal Server Error') }

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:bot) { create(:agent_bot, account: account, outgoing_url: url) }
  let(:delivery_id) { SecureRandom.uuid }
  let(:provenance) do
    { native_account_id: account.id, native_inbox_id: inbox.id, native_bot_id: bot.id, delivery_id: delivery_id, secret: bot.secret }
  end

  before do
    create(:agent_bot_inbox, inbox: inbox, agent_bot: bot)
    ActiveJob::Base.queue_adapter = :test
  end

  after do
    clear_enqueued_jobs
    clear_performed_jobs
  end

  it 'queues the job' do
    expect { job }.to have_enqueued_job(described_class)
      .with(url, payload, webhook_type, **provenance)
      .on_queue('high')
  end

  it 'executes perform' do
    expect(Webhooks::Trigger).to receive(:execute).with(url, payload, webhook_type, secret: bot.secret, delivery_id: delivery_id)
    perform_enqueued_jobs { job }
  end

  it 'configures retry handlers for 429 and 500 errors' do
    handlers = described_class.rescue_handlers.map(&:first)

    expect(handlers).to include('Webhooks::Trigger::RetryableError')
  end

  it 'retries 3 times and handles failure after retries are exhausted' do
    allow(Webhooks::Trigger).to receive(:execute).and_raise(retryable_error)
    trigger_instance = instance_double(Webhooks::Trigger, handle_failure: true)
    allow(Webhooks::Trigger).to receive(:new).and_return(trigger_instance)
    allow(Rails.logger).to receive(:warn)

    expect(Webhooks::Trigger).to receive(:execute).exactly(3).times
    expect(trigger_instance).to receive(:handle_failure).with(instance_of(Webhooks::Trigger::RetryableError)).once
    expect(Rails.logger).to receive(:warn).with(/AgentBots::WebhookJob/).exactly(3).times

    perform_enqueued_jobs { job }
  end
end
