class JrcCampaigns::TrafficGate
  TIERS = { 'TIER_50' => 50, 'TIER_250' => 250, 'TIER_2K' => 2000, 'TIER_10K' => 10_000,
            'TIER_100K' => 100_000, 'TIER_UNLIMITED' => 0 }.freeze
  WINDOWS = { 'frequency' => 1, 'weekly' => 7, 'monthly' => 30 }.freeze

  def initialize(recipient, delivery, info)
    @recipient = recipient
    @campaign = recipient.campaign
    @delivery = delivery
    @info = info
    @profile = JrcCampaigns::HealthProfile.find_by(account_id: @campaign.account_id)
  end

  def reserve
    return unless @profile

    @profile.with_lock do
      @rules = @profile.rules_for(@recipient.inbox)
      @policy = JrcCampaigns::QualityPolicy.new(@profile, @recipient.inbox, @info)
      @now = Time.current
      decision = evaluate
      @delivery.update!(metadata: @delivery.metadata.merge('reserved_at' => @now.to_i)) if decision.nil? && capacity_control?
      decision
    end
  end

  private

  def capacity_control?
    keys = %w[portfolio pilot batch spacing rest_hours] + WINDOWS.keys
    @rules['official'] || @rules.values_at(*keys).any? { |value| value.to_i.positive? }
  end

  def evaluate
    protection || individual || portfolio || spacing || pilot || batch
  end

  def individual
    frequency || rest
  end

  def pilot
    cap = @rules['pilot'].to_i
    return unless cap.positive? && @policy.pilot?

    scope = recent.where(inbox_id: @recipient.inbox_id, step: @delivery.step)
    [:pause, 'Lote piloto concluído. Confira a qualidade do modelo antes de retomar.'] if scope.limit(cap).count >= cap
  end

  def protection
    reason = @policy.reason
    [:pause, reason] if reason
  end

  def spacing
    seconds = @rules['spacing'].to_i
    return unless seconds.positive?

    seconds = adjusted(seconds, :up)
    scope = recent.where(inbox_id: @recipient.inbox_id)
    latest = scope.maximum(Arel.sql("GREATEST(sent_at, to_timestamp((metadata->>'reserved_at')::bigint))"))
    [:wait, latest + seconds.seconds + 1.second] if latest && latest > @now - seconds.seconds
  end

  def adjusted(value, direction)
    return value unless @policy.caution?

    reduction = @rules['reduction'].to_i / 100.0
    direction == :up ? (value * (1 + reduction)).ceil : [(value * (1 - reduction)).floor, 1].max
  end

  def contacts
    @contacts ||= JrcCampaigns::Recipient.where(campaign: @campaign.account.jrc_campaigns.where(delivery_channel: 'whatsapp'))
  end

  def recent(days = 1)
    since = @now - days.days
    JrcCampaigns::Delivery.where(recipient: contacts).where.not(id: @delivery.id)
                          .where("sent_at > ? OR (status IN ('sending','unknown') AND (metadata->>'reserved_at')::bigint > ?)", since, since.to_i)
  end

  def forms
    JrcCampaigns::Response.phone_forms(@recipient.phone_number)
  end

  def frequency
    hours = @rules['rest_hours'].to_i
    if hours.positive? && recent(hours / 24.0).exists?(recipient: contacts.where(phone_number: forms))
      return [:skip, "Intervalo mínimo de #{hours}h entre ofertas."]
    end

    window_limit
  end

  def window_limit
    WINDOWS.each do |field, days|
      limit = @rules[field].to_i
      next unless limit.positive?

      scope = recent(days).where(recipient: contacts.where(phone_number: forms))
      return [:skip, "Limite individual atingido em #{days * 24} horas."] if scope.limit(limit).count >= limit
    end
    nil
  end

  def rest
    return unless @rules['progressive']

    streak = restrictions
    return if streak.empty?

    hours = JrcCampaigns::AudienceInsights::HOURS.fetch(streak.size - 1)
    at = [streak.first.failed_at, streak.first.sent_at].compact.max
    [:skip, "Descanso individual de #{hours}h após restrição da Meta."] if at + hours.hours > @now
  end

  def restrictions
    rows = contacts.where(phone_number: forms).where.not(id: @recipient.id)
                   .where('failed_at > ? OR sent_at > ?', @now - 15.days, @now - 15.days)
                   .order(Arel.sql('GREATEST(failed_at, sent_at) DESC')).limit(5)
    rows.take_while { |row| JrcCampaigns::FailureReason.category(row.metadata['meta_error_code'], row.error_message) == 'marketing' }
  end

  def portfolio
    limit = capacity
    return [:pause, 'Limite oficial indisponível ou desatualizado. Consulte a Meta antes de retomar.'] if limit.nil?
    return unless limit.positive?

    phones = portfolio_contacts.where(id: recent.select(:recipient_id)).distinct.pluck(:phone_number).compact
    return if phones.intersect?(forms)

    unique = phones.to_set { |phone| JrcCampaigns::Response.phone_forms(phone).last }
    [:pause, 'Limite compartilhado de contatos da conta em 24 horas atingido.'] if unique.size >= limit
  end

  def portfolio_contacts
    raw_mapping = ENV['JRC_CAMPAIGN_PORTFOLIOS'].presence
    return contacts unless raw_mapping

    groups = portfolio_mapping(raw_mapping)
    waba = @recipient.inbox.channel.provider_config['business_account_id'].to_s
    group = groups[waba]
    return contacts if group.blank?

    excluding_other_groups(groups, group)
  rescue JSON::ParserError, TypeError, NoMethodError
    contacts
  end

  def portfolio_mapping(raw_mapping)
    groups = JSON.parse(raw_mapping).fetch(@campaign.account_id.to_s, {})
    return {} unless groups.is_a?(Hash)
    return {} unless groups.all? { |id, value| id.match?(/\A\d+\z/) && value.is_a?(String) && value.present? }

    groups
  end

  def excluding_other_groups(groups, group)
    # Count unmapped or disconnected senders conservatively, never across tenants.
    others = @campaign.account.inboxes.where(channel_type: 'Channel::Whatsapp').includes(:channel).select do |box|
      key = box.channel&.provider_config.to_h['business_account_id'].to_s
      groups[key].present? && groups[key] != group
    end
    contacts.where.not(inbox_id: others.map(&:id)).or(contacts.where(inbox_id: nil))
  end

  def capacity
    local = @rules['portfolio'].to_i
    return local unless @rules['official']

    tier = TIERS[@profile.tier(@recipient.inbox)]
    return unless tier

    [local, tier].select(&:positive?).min || 0
  end

  def batch_history
    scope = JrcCampaigns::Delivery.where(recipient: @recipient.execution.recipients).where.not(id: @delivery.id)
    resumed = @campaign.events.where(event_type: 'traffic_resumed').maximum(:occurred_at)
    resumed ? scope.where('updated_at > ?', resumed) : scope
  end

  def evaluate_batch(limit)
    threshold = @rules['failure_percent'].to_i
    return unless threshold.positive? || @rules['adaptive']

    scope = batch_history
    results = scope.where(status: %w[sent delivered read failed unknown]).order(id: :desc).limit(limit).pluck(:status)
    return if results.size < limit

    failures = results.tally.values_at('failed', 'unknown').compact.sum
    @batch_limit = [limit - failures, 1].max if @rules['adaptive']
    return unless threshold.positive?

    [:pause, "Pausa preventiva: #{failures} falhas ou incertezas em #{limit} envios."] if failures * 100 >= threshold * limit
  end

  def batch
    limit = @rules['batch'].to_i
    return unless limit.positive?

    limit = ramp_limit(limit) if @rules['adaptive']
    limit = adjusted(limit, :down)
    risk = evaluate_batch(limit)
    return risk if risk

    batch_delay(@batch_limit || limit)
  end

  def ramp_limit(limit)
    initial = @rules['initial'].to_i
    return limit unless initial.positive?

    delivered = batch_history.where(status: %w[delivered read]).count
    [limit, initial + (delivered * @rules['growth'].to_i / 100)].min
  end

  def batch_interval
    (adjusted(@rules.fetch('interval').minutes.to_i, :up) + @rules['observe'].to_i).seconds
  end

  def batch_delay(limit)
    interval = batch_interval
    times = recent(interval.to_f / 86_400).where(recipient: @campaign.recipients).pluck(:sent_at, Arel.sql("metadata->>'reserved_at'"))
    times = times.map { |sent, reserved| sent || Time.zone.at(reserved.to_i) }.select { |at| at > @now - interval }.sort
    [:wait, times[-limit] + interval + 1.second] if times.size >= limit
  end
end
