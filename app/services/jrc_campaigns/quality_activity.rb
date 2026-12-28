# Aggregates only. A reply is associated with a recipient, not necessarily a specific message.
class JrcCampaigns::QualityActivity
  def initialize(inbox)
    @inbox = inbox
    @campaigns = inbox.account.jrc_campaigns.where(delivery_channel: 'whatsapp')
  end

  def summary
    @totals = {}
    @frequency = Hash.new(0)
    deliveries.includes(:step, :recipient).find_each { |delivery| count(delivery) }
    { 'rows' => @totals.values, 'repeated' => @frequency.count { |_, n| n > 1 },
      'active' => active_ids, 'withdrawals' => withdrawals }
  end

  private

  def active_ids
    @campaigns.where(status: 'running').select do |campaign|
      campaign.sending_inbox_links.any? { |link| link.inbox.id == @inbox.id }
    end.map(&:id)
  end

  def withdrawals
    @inbox.account.jrc_campaign_blacklists.where(created_at: 24.hours.ago..Time.current).count
  end

  def deliveries
    audience = JrcCampaigns::Recipient.where(campaign: @campaigns, inbox_id: @inbox.id)
    JrcCampaigns::Delivery.where(inbox_id: @inbox.id, recipient: audience)
                          .where('sent_at >= ? OR failed_at >= ?', 24.hours.ago, 24.hours.ago)
  end

  def count(delivery)
    row = delivery.recipient
    key = template_key(delivery.step)
    bucket = @totals[[row.campaign_id, key]] ||= initial(row.campaign_id, key)
    count_sent(bucket, delivery, row) if delivery.sent_at
    return unless delivery.failed_at

    bucket['failed'] += 1
    code = row.metadata['meta_error_code'].to_s.presence || 'sem código'
    bucket['errors'][code] += 1
  end

  def count_sent(bucket, delivery, row)
    @frequency[JrcCampaigns::Response.phone_forms(row.phone_number).last] += 1
    bucket['sent'] += 1
    bucket['delivered'] += 1 if delivery.delivered_at || delivery.read_at
    bucket['read'] += 1 if delivery.read_at
    bucket['replied'] += 1 if row.replied_at && row.replied_at >= delivery.sent_at
    bucket['hour'] += 1 if delivery.sent_at >= 1.hour.ago
  end

  def template_key(step)
    config = step.attributes.merge(step.inbox_overrides.to_h[@inbox.id.to_s].to_h)
    config.values_at('template_name', 'template_language').join('/')
  end

  def initial(id, key)
    { 'campaign' => id, 'template' => key, 'sent' => 0, 'hour' => 0, 'failed' => 0, 'delivered' => 0,
      'read' => 0, 'replied' => 0, 'errors' => Hash.new(0) }
  end
end
