class JrcCampaigns::AudienceInsights
  HOURS = [24, 48, 72, 168, 360].freeze

  def initialize(campaign)
    @campaign = campaign
    @account = campaign.account
  end

  def call(phones = nil)
    return unless @campaign.whatsapp?

    phones ||= @campaign.review_snapshot.fetch('recipients').pluck('destination')
    forms = phones.flat_map { |phone| JrcCampaigns::Response.phone_forms(phone) }.uniq
    history = attempts(forms)
    load_exclusions
    @at = [Time.current, @campaign.scheduled_at].compact.max
    rows = phones.map { |phone| summarize(phone, history.fetch(key(phone), [])) }
    { rows: rows, at: @at, hours: HOURS, blocked: @blocked.size }
  end

  private

  def load_exclusions
    @blocked = @account.jrc_campaign_blacklists.pluck(:phone_number).to_set { |phone| key(phone) }
    @stops = JrcCampaigns::Response.stops(@account).pluck(:phone).to_set { |phone| key(phone) }
  end

  def key(phone)
    JrcCampaigns::Response.phone_forms(phone).last
  end

  def attempts(forms)
    scope = JrcCampaigns::Recipient.where(campaign: @account.jrc_campaigns.where(delivery_channel: 'whatsapp'), phone_number: forms)
    scope.where('sent_at IS NOT NULL OR failed_at IS NOT NULL OR delivered_at IS NOT NULL')
         .pluck(:phone_number, :sent_at, :failed_at, :delivered_at, :read_at, :replied_at, Arel.sql("metadata->>'meta_error_code'"), :error_message)
         .group_by { |row| key(row.first) }
  end

  def summarize(phone, rows)
    rows.sort_by! { |row| attempted_at(row) }.reverse!
    at = attempted_at(rows.first) if rows.any?
    reasons = rows.map { |row| JrcCampaigns::FailureReason.category(row[6], row[7]) }
    streak = recent_streak(rows, reasons)
    consecutive = reasons.take_while { |reason| reason == 'marketing' }.size
    totals(rows).merge(recent_streak: streak, phone: phone, last_attempt: at, restrictions: consecutive,
                       refused: @stops.include?(key(phone)) || reasons.include?('opt_out'), blocked: @blocked.include?(key(phone)),
                       rest: HOURS.select { |hours| at && at > @at - hours.hours })
  end

  def recent_streak(rows, reasons)
    recent = rows.first(5).take_while { |row| attempted_at(row) > @at - 15.days }
    reasons.first(recent.size).take_while { |reason| reason == 'marketing' }.size
  end

  def attempted_at(row)
    row.values_at(1, 2, 3).compact.max
  end

  def totals(rows)
    { delivered: rows.count { |row| row[3] }, read: rows.count { |row| row[4] }, replied: rows.count { |row| row[5] },
      last_delivery: rows.filter_map { |row| row[3] }.max }
  end
end
