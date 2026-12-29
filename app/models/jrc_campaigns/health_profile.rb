class JrcCampaigns::HealthProfile < ApplicationRecord
  self.table_name = 'jrc_campaign_health_profiles'
  belongs_to :account
  LIMITS = { 'pilot' => 10_000, 'portfolio' => 1_000_000, 'batch' => 10_000, 'interval' => 1440, 'frequency' => 50,
             'spacing' => 3600, 'rest_hours' => 720, 'initial' => 10_000, 'reduction' => 99,
             'observe' => 3600, 'growth' => 100, 'weekly' => 350, 'monthly' => 1500, 'failure_percent' => 100 }.freeze
  COLORS = %w[GREEN YELLOW RED UNKNOWN].freeze

  def limits_for(values)
    limits = {}
    LIMITS.each do |key, maximum|
      value = Integer(values.fetch(key, 0))
      raise ArgumentError unless value.between?(0, maximum)

      limits[key] = value
    end
    raise ArgumentError if limits['batch'].positive? != limits['interval'].positive?

    raise ArgumentError if limits['failure_percent'].positive? && limits['batch'].zero?

    raise ArgumentError if limits['initial'] > limits['batch']

    limits
  end

  def rules_for(inbox)
    raise ArgumentError unless inbox.account_id == account_id

    settings.merge(settings.dig('overrides', inbox.id.to_s) || {})
  end

  def overrides(values)
    overrides = values.fetch('overrides', {})
    raise ArgumentError unless overrides.is_a?(Hash)

    rules = overrides.transform_values do |override|
      raise ArgumentError unless override.is_a?(Hash) && (override.keys - LIMITS.keys).empty?

      limits_for(values.merge(override)).slice(*override.keys)
    end
    ids = account.inboxes.where(channel_type: 'Channel::Whatsapp').ids.map(&:to_s)
    raise ArgumentError if (rules.keys - ids).any?

    rules
  end

  CADENCE = { 'idle_minutes' => 30, 'refresh_minutes' => 15, 'running_minutes' => 5 }.freeze

  def cadence(values)
    CADENCE.to_h do |key, default|
      minutes = Integer(values.fetch(key, default))
      raise ArgumentError unless [5, 10, 15, 20, 30].include?(minutes)

      [key, minutes]
    end
  end

  def configure!(values)
    limits = limits_for(values).merge(cadence(values))
    colors = Array(values['pause'])
    raise ArgumentError if (colors - (COLORS - ['GREEN'])).any?

    raise ArgumentError if values['official'] == true && values['monitor'] != true

    with_lock do
      flags = %w[adaptive progressive official monitor].index_with { |key| values[key] == true }
      flags['internal_guard'] = values.fetch('internal_guard', settings['internal_guard']) == true
      data = settings.slice('notices').merge(limits, flags, 'pause' => colors, 'overrides' => overrides(values))
      update!(settings: data)
    end
  end

  def record!(inbox, sample)
    raise ArgumentError unless account_id == inbox.account_id

    with_lock do
      key = inbox.id.to_s
      previous = samples.dig(key, 0)
      next sample if previous && previous['at'] > sample['at']

      history = retained([sample, *samples[key]])
      update!(samples: samples.merge(key => history), settings: with_notices(key, sample, previous))
      previous
    end
  end

  def with_notices(key, sample, previous)
    return settings unless alertable?(sample, previous)

    notice = notice_details(key, sample, issues(sample).size, tier_missing?(sample))
    settings.merge('notices' => [notice, *settings['notices']].first(100))
  end

  def tier_missing?(sample)
    settings['official'] && !JrcCampaigns::TrafficGate::TIERS.key?(sample['tier'])
  end

  def issues(sample)
    sample.fetch('templates', {}).reject do |name, color|
      color == 'GREEN' && sample.dig('details', name, 'status') == 'APPROVED'
    end
  end

  def alertable?(sample, previous)
    return false if sample.except('at', 'activity', 'failures') == previous.to_h.except('at', 'activity', 'failures')

    tier_missing?(sample) || sample['error'] || sample['number'] != 'GREEN' || sample['status'] != 'CONNECTED' || issues(sample).any?
  end

  def notice_details(key, sample, count, missing)
    reason = "Caixa #{key} · Número #{sample['number']} · #{count} modelos em atenção"
    reason += ' · Limite indisponível' if missing
    reason += ' · Consulta incompleta' if sample['error']
    ['WhatsApp', Time.zone.at(sample.fetch('at')).iso8601, reason]
  end

  def retained(rows)
    cutoff = 90.days.ago.to_i
    valid = rows.take_while { |row| row['at'] >= cutoff }
    valid.first(96) + valid.drop(96).uniq { |row| [row['at'].to_i / 86_400, row['number'], row['templates'], row['details'], row['status']] }
  end

  def tier(inbox)
    sample = samples.dig(inbox.id.to_s, 0)
    return unless fresh?(sample, inbox)
    return unless sample['phone_id'].present? && sample['phone_id'] == inbox.channel.provider_config['phone_number_id']

    sample['tier']
  end

  def fresh?(sample, inbox)
    return false unless sample && !sample['error'] && sample['phone_id'].present?
    return false unless sample.fetch('at', 0).to_i.between?(30.minutes.ago.to_i, Time.current.to_i)

    matches_channel?(sample, inbox)
  end

  def matches_channel?(sample, inbox)
    return false unless sample['phone_id'] == inbox.channel.provider_config['phone_number_id']

    sample['waba'].present? && sample['waba'] == inbox.channel.provider_config['business_account_id']
  end

  def failed_red?(sample, inbox)
    sample && sample['error'] && sample['number'] == 'RED' && matches_channel?(sample, inbox)
  end

  def readings(inbox, info)
    sample = samples.dig(inbox.id.to_s, 0)
    return ['RED'] if failed_red?(sample, inbox)
    return ['UNKNOWN'] unless fresh?(sample, inbox)

    return [sample['number']] if info[:name].blank?

    [sample['number'], sample['templates'].fetch([info[:name], info[:lang_code]].join('/'), 'UNKNOWN')]
  end
end
