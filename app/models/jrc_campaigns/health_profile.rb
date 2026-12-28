class JrcCampaigns::HealthProfile < ApplicationRecord
  self.table_name = 'jrc_campaign_health_profiles'
  belongs_to :account
  LIMITS = { 'portfolio' => 1_000_000, 'batch' => 10_000, 'interval' => 1440, 'frequency' => 50,
             'weekly' => 350, 'monthly' => 1500, 'failure_percent' => 100 }.freeze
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

    limits
  end

  def configure!(values)
    limits = limits_for(values)
    colors = Array(values['pause'])
    raise ArgumentError if (colors - (COLORS - ['GREEN'])).any?

    raise ArgumentError if values['official'] == true && values['monitor'] != true

    with_lock do
      flags = %w[adaptive progressive official monitor].index_with { |key| values[key] == true }
      update!(settings: settings.slice('notices').merge(limits, flags, 'pause' => colors))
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
    return settings if sample.except('at') == previous.to_h.except('at')

    issues = sample.fetch('templates', {}).reject { |_, color| color == 'GREEN' }
    missing = settings['official'] && !JrcCampaigns::TrafficGate::TIERS.key?(sample['tier'])
    return settings if !missing && !sample['error'] && sample['number'] == 'GREEN' && issues.empty?

    notice = notice_details(key, sample, issues.size, missing)
    settings.merge('notices' => [notice, *settings['notices']].first(100))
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
    valid.first(96) + valid.drop(96).uniq { |row| row['at'] / 86_400 }
  end

  def tier(inbox)
    sample = samples.dig(inbox.id.to_s, 0)
    return unless fresh?(sample, inbox)
    return unless sample['phone_id'].present? && sample['phone_id'] == inbox.channel.provider_config['phone_number_id']

    sample['tier']
  end

  def fresh?(sample, inbox)
    return false unless sample && !sample['error'] && sample['at'].to_i.between?(30.minutes.ago.to_i, Time.current.to_i)

    sample['waba'].present? && sample['waba'] == inbox.channel.provider_config['business_account_id']
  end

  def readings(inbox, info)
    sample = samples.dig(inbox.id.to_s, 0)
    return ['UNKNOWN'] unless fresh?(sample, inbox)
    return ['UNKNOWN'] unless sample['phone_id'].present? && sample['phone_id'] == inbox.channel.provider_config['phone_number_id']

    [sample['number'], sample['templates'].fetch([info[:name], info[:lang_code]].join('/'), 'UNKNOWN')]
  end
end
