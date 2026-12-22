# Called inside LaunchService's campaign lock, after approval validation.
class JrcCampaigns::ListLaunch
  def initialize(campaign, execution, cloud)
    @campaign = campaign
    @execution = execution
    @rotation = JrcCampaigns::RotationSelector.new(campaign)
    @window = JrcCampaigns::ScheduleWindow.new(campaign)
    @cloud = cloud
  end

  def perform(entries)
    cursor = Time.current
    cloud_time = @window.next_time(cursor) if @cloud
    entries.each_slice(JrcCampaigns::ListImport::SIZE).with_index do |batch, index|
      rows = batch.map.with_index do |entry, offset|
        cursor = cloud_time || @window.next_time(cursor + yield.seconds)
        attributes(entry, (index * JrcCampaigns::ListImport::SIZE) + offset, cursor)
      end
      JrcCampaigns::Recipient.insert_all!(rows, record_timestamps: true) # rubocop:disable Rails/SkipsModelValidations
    end
    @execution.update!(total_count: entries.size)
    @campaign.update!(estimated_recipients: entries.size)
    enqueue
  end

  private

  def attributes(entry, index, scheduled_at)
    attributes = entry.slice('name', 'email', 'destination', 'phone_number', 'source', 'metadata')
    attributes.merge!(campaign: @campaign, execution: @execution, inbox: @rotation.inbox_for(index), scheduled_at: scheduled_at)
    recipient = JrcCampaigns::Recipient.new(attributes)
    recipient.validate!
    recipient.attributes.except('id', 'created_at', 'updated_at')
  end

  def enqueue
    step_id = @campaign.steps.first.id
    @execution.recipients.select(:id, :scheduled_at).find_each(batch_size: JrcCampaigns::ListImport::SIZE) do |recipient|
      JrcCampaigns::DispatchStepJob.set(wait_until: recipient.scheduled_at).perform_later(recipient.id, step_id)
    end
  end
end
