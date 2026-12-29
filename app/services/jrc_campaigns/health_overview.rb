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
    @signals = JrcCampaigns::QualityHistory.signals(@inbox) if @profile.settings['internal_guard']
    cached = Array(@inbox.channel.message_templates).grep(Hash).map { |row| [row['name'], row['language']].join('/') }
    known = @sample.to_h.fetch('templates', {}).keys
    (known | cached).index_with { |key| reading(key) }
  end

  def reading(key)
    name, language = key.to_s.split('/', 2)
    policy = JrcCampaigns::QualityPolicy.new(@profile, @inbox, { name: name, lang_code: language }, @signals)
    status = current(key ? @sample.to_h.dig('details', key, 'status') : @sample.to_h['status'])
    { color: rating(key), internal_signal: policy.internal_signal, status: status, availability: policy.reason || availability(key, status, policy) }
  end

  def current(value)
    @fresh && value.present? ? value : 'UNKNOWN'
  end

  def rating(key)
    return 'RED' if key.nil? && @profile.failed_red?(@sample, @inbox)

    current(key ? @sample.to_h.dig('templates', key) : @sample.to_h['number'])
  end

  def limited_pilot?(policy)
    policy.pilot? && @profile.rules_for(@inbox)['pilot'].to_i.positive?
  end

  def availability(key, status, policy)
    return 'Sem confirmação recente' if status == 'UNKNOWN'
    return 'Indisponível' if status != (key ? 'APPROVED' : 'CONNECTED')
    return 'Monitoramento desativado' unless @profile.settings['monitor']
    return 'Piloto limitado' if limited_pilot?(policy)
    return 'Atenção à cadência' if policy.caution?

    'Sem impedimento de qualidade'
  end
end
