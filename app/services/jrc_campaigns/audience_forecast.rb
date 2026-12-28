class JrcCampaigns::AudienceForecast
  def initialize(campaign, rules, at)
    @campaign = campaign
    @rules = rules
    @at = at
    @blocked = Set.new
  end

  def eligible(rows)
    JrcCampaigns::TrafficGate::WINDOWS.each do |field, days|
      exclude_frequent(days.days, @rules[field].to_i)
    end
    hours = @rules['rest_hours'].to_i
    exclude_frequent(hours.hours, 1) if hours.positive?
    rows.reject { |row| @blocked.include?(key(row[:phone])) || resting?(row) }
  end

  private

  def key(phone)
    JrcCampaigns::Response.phone_forms(phone).last
  end

  def exclude_frequent(window, limit)
    return unless limit.positive?

    totals = Hash.new(0)
    usage = JrcCampaigns::TrafficGate.usage(@campaign, @at - window)
    usage.joins(:recipient).group('jrc_campaign_recipients.phone_number').count.each do |phone, count|
      totals[key(phone)] += count
    end
    totals.each { |phone, count| @blocked.add(phone) if count >= limit }
  end

  def resting?(row)
    return false unless @rules['progressive'] && row[:recent_streak].positive?

    hours = JrcCampaigns::AudienceInsights::HOURS.fetch(row[:recent_streak] - 1)
    row[:last_attempt] + hours.hours > @at
  end
end
