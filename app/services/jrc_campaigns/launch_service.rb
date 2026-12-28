class JrcCampaigns::LaunchService
  def initialize(campaign)
    @campaign = campaign
  end

  def perform(expected_at: nil)
    state = nil
    JrcCampaigns::QualityMonitor.before_launch(campaign) if due_for_check?(expected_at)
    campaign.with_lock do
      next if obsolete?(expected_at)
      next campaign.latest_execution if already_running?

      state = campaign.attributes.slice('account_id', 'status', 'updated_at')
      validate_launch!

      launch_execution
    end
  rescue StandardError => e
    JrcCampaigns::LaunchFailure.record(campaign, state, e) if state
    raise
  end

  private

  attr_reader :campaign

  def due_for_check?(expected)
    !obsolete?(expected) && !already_running? && (campaign.scheduled? || campaign.running?)
  end

  def already_running?
    campaign.running? && campaign.latest_execution&.running?
  end

  def obsolete?(expected)
    return true if expected && (!campaign.scheduled? || campaign.scheduled_at.to_i != expected.to_i)
    return true if campaign.status.in?(%w[canceled paused completed])

    campaign.scheduled? && campaign.scheduled_at.future?
  end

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
    if campaign.scheduled?
      scheduled_preflight!
    else
      verify_confirmation! if campaign.running? && campaign.trigger_type == 'scheduled' && !campaign.sequence_stage?
      campaign.ensure_approved!
      JrcCampaigns::QualityPolicy.check!(campaign)
    end
    raise ArgumentError, 'A etapa ainda não começou.' if campaign.sequence_stage? && campaign.scheduled_at.future?
  end

  def verify_confirmation!
    JrcCampaigns::ScheduleGuard.check!(campaign, manual: true)
    return unless campaign.started_at && campaign.started_at < 15.minutes.ago

    raise JrcCampaigns::ScheduleGuard::Closed, 'Confirmação vencida. Revise o início.'
  end

  def scheduled_preflight!
    JrcCampaigns::ScheduleGuard.check!(campaign)
    JrcCampaigns::Preflight.new(campaign).check!(workers: false)
    campaign.events.create!(event_type: 'preflight', occurred_at: Time.current, payload: { checkpoint: 'launch' })
    JrcCampaigns::ScheduleGuard.check!(campaign)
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
      cursor = scheduled_at
    end
  end
end
