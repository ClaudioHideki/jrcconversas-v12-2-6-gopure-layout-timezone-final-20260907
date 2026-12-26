class JrcCampaigns::Progress
  UNCERTAIN = "EXISTS (SELECT 1 FROM jrc_campaign_deliveries d WHERE d.recipient_id = jrc_campaign_recipients.id
                       AND (d.status = 'unknown' OR (d.status = 'sending' AND d.updated_at < NOW() - INTERVAL '5 minutes')
                            OR d.metadata ? 'reconciliation_error'))".freeze
  PENDING = "(status IN ('queued','processing') OR metadata ? 'pending_step_id' OR #{UNCERTAIN})".freeze

  def self.for(execution)
    new(execution.recipients).summary
  end

  def initialize(scope)
    @scope = scope
  end

  def summary
    fields = {
      total: 'TRUE', queued: "status = 'queued'", processing: "status = 'processing'",
      pending: PENDING,
      sent: 'sent_at IS NOT NULL', delivered: 'delivered_at IS NOT NULL', read: 'read_at IS NOT NULL',
      replied: 'replied_at IS NOT NULL', failed: "status = 'failed'", skipped: "status = 'skipped'",
      blocked: "status = 'skipped' AND error_message ~* 'bloque|blacklist|recus|revog'",
      recovered: "metadata ? 'dispatch_recovery'",
      waiting: 'sent_at IS NOT NULL AND delivered_at IS NULL AND read_at IS NULL AND failed_at IS NULL AND replied_at IS NULL',
      uncertain: UNCERTAIN
    }
    counts = @scope.reorder(nil).pick(*fields.values.map { |where| Arel.sql("COUNT(*) FILTER (WHERE #{where})") })
    result = fields.keys.zip(counts).to_h
    result[:processed] = result[:total] - result[:pending]
    result[:eligible] = result[:total] - result[:blocked]
    result[:progress] = result[:total].zero? ? 0 : (result[:processed] * 100.0 / result[:total]).floor(2)
    result
  end
end
