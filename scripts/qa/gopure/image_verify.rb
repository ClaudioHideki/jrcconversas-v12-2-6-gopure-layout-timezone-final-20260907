# frozen_string_literal: true

require 'sidekiq/api'
require 'sidekiq/cron/job'
require 'timeout'

raise unless Rails.env.production? && ENV.fetch('GOPURE_FIXTURE') == 'offline'
raise unless ActiveRecord::Base.connection.current_database == 'gopure_image_smoke'

profile = JrcCampaigns::HealthProfile.sole
account = profile.account
box = account.inboxes.sole
campaign = account.jrc_campaigns.sole
raise unless profile.settings.fetch('monitor') && campaign.scheduled? && campaign.sent_count.zero?
raise unless campaign.scheduled_at.in_time_zone('America/Sao_Paulo').hour == 15 && campaign.estimated_recipients == 3

client = JrcNico::RuntimeClient.new

def client.transport(path, payload, account_id:)
  raise unless path == '/v1/operate'

  { 'request_id' => JSON.parse(payload).fetch('request_id'), 'account_id' => account_id, 'reply' => 'QA', 'mode' => 'fixture',
    'tool' => 'none', 'arguments' => '{}', 'model' => 'fixture', 'usage' => nil }
end

result = client.operate(account_id: account.id, request_id: SecureRandom.uuid)
raise unless result.values_at('arguments', 'reply') == [{}, 'QA']

raise unless Sidekiq::Cron::Job.find('jrc_campaigns_quality_job')&.enabled?
raise unless Sidekiq::ProcessSet.new.any?

previous = profile.samples.fetch(box.id.to_s).first.fetch('at')
sleep 6
JrcCampaigns::QualityJob.perform_later(profile.id)
Timeout.timeout(90) do
  sleep 1 until profile.reload.samples.fetch(box.id.to_s).first.fetch('at') > previous
end
raise unless profile.samples.fetch(box.id.to_s).first.fetch('number') == 'GREEN'

# Committed UI schedule stays intact. This synthetic interruption never commits jobs.
ActiveRecord::Base.transaction do
  user = campaign.created_by
  trial = account.jrc_campaigns.create!(name: 'Recovery QA', created_by: user, inbox: box, audience_type: 'sanitized_list',
                                        audience_config: campaign.audience_config,
                                        sending_window: { start: '00:00', end: '23:59', days: (0..6).to_a, timezone: 'UTC' })
  trial.steps.create!(kind: 'template', position: 0, template_name: 'approved', template_language: 'pt_BR')
  trial.request_review!
  trial.approve!(user, trial.review_digest)
  execution = JrcCampaigns::LaunchService.new(trial).perform
  raise unless execution.recipients.size == 3

  execution.recipients.each { |row| row.update!(scheduled_at: 5.minutes.ago) }
  recovery = JrcCampaigns::Recovery.new(trial, JrcCampaigns::PendingJobs.new)
  raise unless recovery.perform == 3 && recovery.perform.zero?

  raise ActiveRecord::Rollback
end
# Rollback removes the trial from PostgreSQL, but not from the in-memory association.
persisted = account.reload.jrc_campaigns.sole
raise unless persisted.id == campaign.id && persisted.scheduled? && persisted.sent_count.zero?

puts 'QA verification complete'
