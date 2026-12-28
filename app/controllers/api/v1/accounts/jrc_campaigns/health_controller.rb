class Api::V1::Accounts::JrcCampaigns::HealthController < Api::V1::Accounts::JrcCampaigns::BaseController
  def show
    profile = JrcCampaigns::HealthProfile.find_by(account: Current.account)
    alerts = recent_events
    settings = profile&.settings || {}
    alerts = (alerts + Array(settings['notices'])).sort_by { |_, at, _| at.to_time }.last(100).reverse
    render json: { alerts: alerts, settings: settings.except('notices'), samples: profile&.samples || {},
                   inboxes: Current.account.inboxes.where(channel_type: 'Channel::Whatsapp').pluck(:id, :name).to_h,
                   blocked: Current.account.jrc_campaign_blacklists.count }
  end

  def update
    profile = JrcCampaigns::HealthProfile.create_or_find_by!(account: Current.account)
    fields = %i[refresh_minutes monitor adaptive official progressive] + JrcCampaigns::HealthProfile::LIMITS.keys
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

  def recent_events
    scope = JrcCampaigns::Event.where(campaign: Current.account.jrc_campaigns, event_type: %w[monitor_alert schedule_risk])
    scope.order(occurred_at: :desc).limit(50).pluck(:campaign_id, :occurred_at, Arel.sql("payload->>'reason'"))
  end
end
