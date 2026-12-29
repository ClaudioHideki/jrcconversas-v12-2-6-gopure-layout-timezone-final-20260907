# Read-only cohorts by attempt time. Monitoring snapshots overlap and cannot be summed.
class JrcCampaigns::QualityHistory
  ACTIVITY_SQL = <<~SQL.squish
    WITH attempts AS (
      SELECT d.sent_at, d.delivered_at, d.read_at, d.failed_at, r.replied_at,
             r.metadata->>'meta_error_code' AS code,
             COALESCE(NULLIF(d.metadata->>'model_key', ''),
               CONCAT(COALESCE(s.inbox_overrides->(d.inbox_id::text)->>'template_name', s.template_name),
                      '/', COALESCE(s.inbox_overrides->(d.inbox_id::text)->>'template_language', s.template_language))) AS template
      FROM jrc_campaign_deliveries d
      JOIN jrc_campaign_recipients r ON r.id = d.recipient_id AND r.inbox_id = d.inbox_id
      JOIN jrc_campaigns c ON c.id = r.campaign_id
      JOIN jrc_campaign_steps s ON s.id = d.step_id AND s.campaign_id = c.id
      WHERE c.account_id = ? AND c.delivery_channel = 'whatsapp' AND d.inbox_id = ?
        AND COALESCE(d.sent_at, d.failed_at) BETWEEN ? AND ?
    )
    SELECT template, COUNT(sent_at) AS sent, COUNT(failed_at) AS failed,
           COUNT(sent_at) FILTER (WHERE delivered_at IS NOT NULL OR read_at IS NOT NULL) AS delivered,
           COUNT(sent_at) FILTER (WHERE read_at IS NOT NULL) AS read,
           COUNT(sent_at) FILTER (WHERE replied_at >= sent_at) AS replied,
           COUNT(failed_at) FILTER (WHERE code = '131049') AS restrictions,
           COUNT(failed_at) FILTER (WHERE code = '131050') AS refusals
    FROM attempts GROUP BY template
  SQL
  private_constant :ACTIVITY_SQL

  def self.signals(inbox)
    now = Time.current
    rows = ApplicationRecord.uncached { new(inbox, (now - 7.days)..now).call.fetch(:rows) }
    rows.to_h { |row| [row.fetch('template'), signal(row)] }
  end

  def self.signal(row)
    return 'RED' if row.fetch('errors').fetch('131050').positive?
    return 'YELLOW' if row.fetch('failed').positive?
    return 'UNKNOWN' if row.fetch('sent').zero?

    row.fetch('delivered').positive? ? 'GREEN' : 'YELLOW'
  end

  def initialize(inbox, period)
    @inbox = inbox
    @period = period
  end

  def call
    rows = ApplicationRecord.connection.select_all(query).to_a
    rows.each do |row|
      row['errors'] = { '131049' => row.delete('restrictions'), '131050' => row.delete('refusals') }
    end
    { rows: rows }
  end

  private

  def query
    ApplicationRecord.sanitize_sql_array([ACTIVITY_SQL, @inbox.account_id, @inbox.id, @period.begin, @period.end])
  end
end
