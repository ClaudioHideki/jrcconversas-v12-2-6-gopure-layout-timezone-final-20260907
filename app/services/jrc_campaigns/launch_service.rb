class JrcCampaigns::LaunchService
  def initialize(campaign)
    @campaign = campaign
  end

  def perform
    campaign.with_lock do
      next if campaign.status.in?(%w[canceled paused completed])
      next campaign.latest_execution if campaign.running? && campaign.latest_execution&.running?

      validate_launch!

      launch_execution
    end
  rescue StandardError => e
    campaign.update_columns(status: 'draft', last_error: e.message) # rubocop:disable Rails/SkipsModelValidations
    raise
  end

  private

  attr_reader :campaign

  def launch_execution
    execution = start_execution
    rows = campaign.review_snapshot.fetch('recipients')
    if campaign.audience_type == 'sanitized_list' && rows.size > JrcCampaigns::ListImport::SIZE
      JrcCampaigns::ListLaunch.new(campaign, execution, cloud_only?).perform(rows) { random_delay }
    else
      build_recipients(execution)
      schedule_recipients(execution)
    end
    JrcCampaigns::EventLogger.call(campaign: campaign, execution: execution, event_type: 'execution_started')
    execution
  end

  def validate_launch!
    campaign.ensure_approved!
    raise ArgumentError, 'A etapa ainda não começou.' if campaign.sequence_stage? && campaign.scheduled_at.future?
  end

  def build_recipients(execution)
    rotation = JrcCampaigns::RotationSelector.new(campaign)

    campaign.review_snapshot.fetch('recipients').each_with_index do |entry, index|
      create_recipient(execution, entry, rotation.inbox_for(index))
    end

    execution.update!(total_count: execution.recipients.count)
    campaign.update!(estimated_recipients: execution.total_count)
  end

  def schedule_recipients(execution)
    if execution.recipients.empty?
      execution.update!(status: 'completed', completed_at: Time.current)
      campaign.update!(status: 'completed', completed_at: Time.current)
      return
    end

    enqueue_recipients(execution)
  end

  def random_delay
    min = campaign.delay_min_seconds.to_i
    max = campaign.delay_max_seconds.to_i
    return min if max <= min

    rand(min..max)
  end

  def start_execution
    campaign.update!(status: 'running', started_at: campaign.started_at || Time.current, last_execution_at: Time.current, last_error: nil)
    campaign.executions.create!(
      run_number: campaign.executions.maximum(:run_number).to_i + 1,
      status: 'running',
      started_at: Time.current
    )
  end

  def create_recipient(execution, entry, inbox)
    execution.recipients.create!(
      campaign: campaign,
      contact: campaign.account.contacts.find_by(id: entry['contact_id']),
      inbox: inbox,
      name: entry['name'],
      email: entry['email'],
      destination: entry['destination'],
      phone_number: entry['phone_number'],
      source: entry['source'],
      metadata: entry['metadata']
    )
  end

  def cloud_only?
    campaign.whatsapp? && campaign.sending_inbox_links.all? do |link|
      link.inbox.channel_type == 'Channel::Whatsapp' && link.inbox.channel.provider == 'whatsapp_cloud'
    end
  end

  def enqueue_recipients(execution)
    cloud_only = cloud_only?
    cursor = Time.current
    window = JrcCampaigns::ScheduleWindow.new(campaign)
    execution.recipients.order(:id).each do |recipient|
      cursor += random_delay.seconds unless cloud_only
      scheduled_at = window.next_time(cursor)
      recipient.update!(scheduled_at: scheduled_at)
      JrcCampaigns::DispatchStepJob.set(wait_until: scheduled_at).perform_later(recipient.id, campaign.steps.first.id)
      cursor = scheduled_at
    end
  end
end
