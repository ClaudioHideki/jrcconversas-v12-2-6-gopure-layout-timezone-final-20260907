require 'sidekiq/api'

# One queue inventory per sweep, shared by every campaign and recipient.
class JrcCampaigns::PendingJobs
  def initialize
    @keys = Set.new
    [Sidekiq::Queue.new('low'), Sidekiq::ScheduledSet.new, Sidekiq::RetrySet.new].each do |set|
      set.each { |job| index(job.item) }
    end
    Sidekiq::WorkSet.new.each { |_, _, work| index(work.payload) }
  end

  def include?(job, *args)
    @keys.include?([job.name, *args])
  end

  private

  def index(item)
    item = JSON.parse(item) if item.is_a?(String)
    data = item['args']&.first
    return unless data.is_a?(Hash) && data['job_class'].to_s.start_with?('JrcCampaigns::')

    @keys << [data['job_class'], *data['arguments']]
  end
end
