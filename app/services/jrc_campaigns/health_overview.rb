class JrcCampaigns::HealthOverview
  def initialize(profile, inbox, cadence)
    @profile = profile
    @cadence = cadence
    @inbox = inbox
    @sample = profile.samples.dig(inbox.id.to_s, 0)
    @fresh = profile.fresh?(@sample, inbox)
  end

  def call
    { phone: @inbox.channel.phone_number, number: reading(nil), models: models, fresh: @fresh,
      minutes: @cadence.minutes(@inbox) }
  end

  private

  def models
    cached = Array(@inbox.channel.message_templates).grep(Hash).map { |row| [row['name'], row['language']].join('/') }
    known = @sample.to_h.fetch('templates', {}).keys
    (known | cached).to_h { |key| [key, reading(key)] }
  end

  def reading(key)
    name, language = key.to_s.split('/', 2)
    policy = JrcCampaigns::QualityPolicy.new(@profile, @inbox, name: name, lang_code: language)
    status = key ? @sample&.dig('details', key, 'status') : @sample&.dig('status')
    color = key ? @sample&.dig('templates', key) : @sample&.dig('number')
    { color: @fresh ? color.presence || 'UNKNOWN' : 'UNKNOWN', status: @fresh ? status.presence || 'UNKNOWN' : 'UNKNOWN',
      availability: availability(key, status, policy) }
  end

  def availability(key, status, policy)
    return policy.reason if policy.reason
    return 'Sem confirmação recente' unless @fresh && status.present? && status != 'UNKNOWN'
    return 'Indisponível' if status != (key ? 'APPROVED' : 'CONNECTED')
    return 'Monitoramento desativado' unless @profile.settings['monitor']
    return 'Piloto limitado' if policy.pilot? && @profile.rules_for(@inbox)['pilot'].to_i.positive?
    return 'Atenção à cadência' if policy.caution?

    'Sem impedimento de qualidade'
  end
end
