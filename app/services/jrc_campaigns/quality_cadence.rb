class JrcCampaigns::QualityCadence
  def initialize(profile)
    @profile = profile
  end

  def minutes(inbox)
    key = mode(inbox)
    @profile.settings.fetch(key, JrcCampaigns::HealthProfile::CADENCE.fetch(key))
  end

  def mode(inbox)
    statuses = activity.fetch(inbox.id, [])
    return 'running_minutes' if statuses.include?('running')
    return 'refresh_minutes' if statuses.include?('scheduled')

    'idle_minutes'
  end

  def due?(inbox, mode)
    sample = @profile.samples.dig(inbox.id.to_s, 0)
    return true unless sample && @profile.matches_channel?(sample, inbox)

    elapsed = Time.current.to_f - sample.fetch('at', 0)
    return elapsed >= retry_delay(sample) if sample['error']
    return elapsed >= 5 if %i[manual webhook].include?(mode)
    return elapsed >= 60 if mode == :launch

    elapsed >= minutes(inbox).minutes.to_i - 30
  end

  private

  def retry_delay(sample)
    progressive = 60 * (2**sample.fetch('failures', 1).clamp(1, 6).pred)
    minimum = sample['retry_after'].to_i
    return minimum if minimum > 1800

    progressive.clamp(minimum, 1800)
  end

  def activity
    @activity ||= begin
      scope = @profile.account.jrc_campaigns.where(delivery_channel: 'whatsapp')
      rows = scope.where(status: 'running').or(scope.where(status: 'scheduled', scheduled_at: ..1.hour.from_now))
      rows.each_with_object({}) do |campaign, result|
        campaign.sending_inbox_links.each { |link| (result[link.inbox.id] ||= []) << campaign.status }
      end
    end
  end
end
