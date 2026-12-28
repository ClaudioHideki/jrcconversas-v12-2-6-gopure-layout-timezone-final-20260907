abort unless ENV['RAILS_ENV'] == 'test' && ENV['POSTGRES_DATABASE'] == 'campaign_recovery_gopure_test'

require_relative '../../../config/environment'
require 'timeout'

class IsolatedStorageProbe
  include Sidekiq::Job
  sidekiq_options queue: 'isolated_storage', retry: false

  def perform(id, uuid)
    raise unless ActiveStorage::Blob.find(id).download == uuid

    Rails.root.join('tmp/isolated-qa', uuid).write('ok')
  end
end

if $PROGRAM_NAME == __FILE__
  uuid = SecureRandom.uuid
  blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(uuid), filename: 'probe.txt')
  IsolatedStorageProbe.perform_async(blob.id, uuid)
  proof = Rails.root.join('tmp/isolated-qa', uuid)
  Timeout.timeout(90) { sleep 0.2 until proof.exist? && proof.read == 'ok' }
  puts 'Shared synthetic storage verified'
end
