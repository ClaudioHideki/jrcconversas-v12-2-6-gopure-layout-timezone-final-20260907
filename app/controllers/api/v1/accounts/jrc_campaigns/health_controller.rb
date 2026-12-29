class Api::V1::Accounts::JrcCampaigns::HealthController < Api::V1::Accounts::JrcCampaigns::BaseController
  def show
    return render_activity if request.get? && params.key?(:activity_days)

    profile = JrcCampaigns::HealthProfile.find_by(account: Current.account)
    alerts = recent_events
    settings = profile&.settings || {}
    alerts = (alerts + Array(settings['notices'])).sort_by { |_, at, _| at.to_time }.last(100).reverse
    render json: { alerts: alerts, settings: settings.except('notices'), samples: profile&.samples || {},
                   inboxes: cloud_inboxes, catalog: cloud_catalog(profile),
                   blocked: Current.account.jrc_campaign_blacklists.count }
  end

  def update
    profile = JrcCampaigns::HealthProfile.create_or_find_by!(account: Current.account)
    fields = %i[idle_minutes running_minutes refresh_minutes monitor internal_guard adaptive official progressive]
    fields += JrcCampaigns::HealthProfile::LIMITS.keys
    values = params.require(:settings).permit(*fields, pause: [], overrides: {})
    profile.configure!(values.to_h)
    show
  rescue ArgumentError, TypeError
    render json: { errors: ['Confira os limites e o intervalo dos lotes.'] }, status: :unprocessable_entity
  end

  def refresh
    profile = JrcCampaigns::HealthProfile.create_or_find_by!(account: Current.account)
    JrcCampaigns::QualityMonitor.new(profile).refresh
    show
  end

  private

  def render_activity
    return head :unprocessable_entity unless %w[7 15 30].include?(params[:activity_days])

    at = Time.current
    days = params[:activity_days].to_i
    activity = cloud_channels.to_h { |box| [box.id, JrcCampaigns::QualityHistory.new(box, (at - days.days)..at).call] }
    render json: { activity: activity, at: at.to_i, days: days }
  end

  def cloud_channels
    @cloud_channels ||= Current.account.inboxes.where(channel_type: 'Channel::Whatsapp').includes(:channel).select do |box|
      box.channel&.provider == 'whatsapp_cloud'
    end
  end

  def cloud_inboxes
    cloud_channels.to_h { |box| [box.id, box.name] }
  end

  def cloud_catalog(profile)
    profile ||= JrcCampaigns::HealthProfile.new(account: Current.account, settings: {}, samples: {})
    cadence = JrcCampaigns::QualityCadence.new(profile)
    cloud_channels.to_h { |box| [box.id, JrcCampaigns::HealthOverview.new(profile, box, cadence).call] }
  end

  def recent_events
    scope = JrcCampaigns::Event.where(campaign: Current.account.jrc_campaigns, event_type: %w[monitor_alert schedule_risk])
    scope.order(occurred_at: :desc).limit(50).pluck(:campaign_id, :occurred_at, Arel.sql("payload->>'reason'"))
  end
end
