# Read-only. Never saves a draft or reserves provider capacity.
class JrcCampaigns::Diagnostic
  def initialize(campaign)
    @campaign = campaign
    @account = campaign.account
    @profile = JrcCampaigns::HealthProfile.find_by(account: @account)
    @checks = []
  end

  def call
    return [] unless @campaign.whatsapp?

    preview = JrcCampaigns::AudienceResolver.new(@campaign).preview
    audience(preview)
    phones = preview.fetch(:entries).map(&:phone_number)
    rows = JrcCampaigns::AudienceInsights.new(@campaign).call(phones).fetch(:rows)
    history(rows)
    links.each { |link| inspect_link(link, rows) }
    check('gray', 'Escolha uma caixa para verificar a qualidade.') if links.empty?
    @checks.uniq
  end

  private

  def links
    @links ||= @campaign.persisted? ? @campaign.sending_inbox_links : @campaign.campaign_inboxes.select(&:enabled?)
  end

  def check(level, text)
    @checks << { level: level, text: text }
  end

  def audience(preview)
    count = preview[:estimated_recipients]
    check(count.positive? ? 'green' : 'red', "Público original: #{preview[:found_count]} · Aptos antes dos limites: #{count}")
    blocked = preview[:blacklisted_count] + preview[:blocked_count]
    missing = preview[:without_consent_count]
    check((blocked + missing).positive? ? 'yellow' : 'green', "Bloqueios ou recusas: #{blocked} · Sem consentimento: #{missing}")
  end

  def history(rows)
    affected = rows.count { |row| row[:restrictions].positive? }
    repeated = rows.count { |row| row[:restrictions] > 1 }
    check(affected.positive? ? 'yellow' : 'green', "Última tentativa restrita: #{affected} · Consecutivas: #{repeated}")
    engagement(rows)
  end

  def engagement(rows)
    text = "Entregas: #{rows.sum { |r| r[:delivered] }} · Leituras: #{rows.sum { |r| r[:read] }} · Respostas: #{rows.sum { |r| r[:replied] }}"
    check(rows.any? { |row| row[:last_attempt] } ? 'green' : 'gray', text)
  end

  def inspect_link(link, rows)
    inbox = link.inbox
    raise ArgumentError unless inbox.account_id == @account.id
    return unless inbox.channel_type == 'Channel::Whatsapp' && inbox.channel.provider == 'whatsapp_cloud'

    number_health(inbox)
    @campaign.steps.select { |step| step.kind == 'template' }.each { |step| template(link, step) }
    assess_limits(inbox, rows)
  end

  def assess_limits(inbox, rows)
    rules = @profile&.rules_for(inbox) || {}
    conflicts(inbox)
    eligible = JrcCampaigns::AudienceForecast.new(@campaign, rules, projected_at).eligible(rows)
    excluded = rows.size - eligible.size
    check(excluded.positive? ? 'yellow' : 'green', "Descanso ou frequência: #{excluded} · Elegíveis na caixa #{inbox.name}: #{eligible.size}")
    strategy(rules, eligible)
    capacity(inbox, eligible)
  end

  def template(link, step)
    inbox = link.inbox
    config = step.attributes.merge(step.inbox_overrides.to_h[inbox.id.to_s].to_h)
    info = { name: config['template_name'], lang_code: config['template_language'] }
    quality(inbox, info)
    JrcCampaigns::TemplateConfiguration.new(inbox: inbox, step: config).validate!
    JrcCampaigns::MediaGuard.check_step!(@campaign, link, step)
    check('green', 'Modelo aprovado no catálogo, variáveis, botões e mídia configurados.')
  rescue ArgumentError, KeyError, ActiveRecord::RecordNotFound => e
    check('red', e.message)
  end

  def number_health(inbox)
    return check('gray', "#{inbox.name} · Configure o monitoramento.") unless @profile

    rules = @profile.rules_for(inbox)
    check('yellow', 'Monitoramento automático desativado. Revise as proteções.') unless rules['monitor']
    number = @profile.readings(inbox, {}).first
    check(level(number, rules), "#{inbox.name} · Número: #{number}")
    reason = JrcCampaigns::QualityPolicy.new(@profile, inbox, {}).reason
    check('red', reason) if reason
  end

  def quality(inbox, info)
    return check('gray', 'Escolha o modelo e confira o monitoramento.') unless @profile && info[:name].present?

    policy = JrcCampaigns::QualityPolicy.new(@profile, inbox, info)
    rules = @profile.rules_for(inbox)
    model = @profile.readings(inbox, info)[1]
    check(level(model, rules), "#{info[:name]} · Modelo: #{model || 'UNKNOWN'}")
    approval(inbox, info)
    check('red', policy.reason) if policy.reason
    check('yellow', "Piloto de até #{rules['pilot']} envios em 24h.") if policy.pilot? && rules['pilot'].to_i.positive?
  end

  def approval(inbox, info)
    sample = @profile.samples.dig(inbox.id.to_s, 0)
    return check('gray', 'Aprovação atual da Meta indisponível.') unless @profile.fresh?(sample, inbox)

    status = sample.dig('details', [info[:name], info[:lang_code]].join('/'), 'status')
    return check('gray', 'Aprovação atual da Meta indisponível.') if status.blank? || status == 'UNKNOWN'

    check(status == 'APPROVED' ? 'green' : 'red', "Aprovação da Meta: #{status}")
  end

  def level(color, rules)
    return 'gray' if color.blank? || color == 'UNKNOWN'
    return 'red' if (rules['monitor'] && color == 'RED') || Array(rules['pause']).include?(color)

    color == 'GREEN' ? 'green' : 'yellow'
  end

  def capacity(inbox, rows)
    return check('gray', 'Limite compartilhado sem configuração.') unless @profile

    usage = JrcCampaigns::TrafficGate.usage(@campaign, projected_at - 24.hours)
    data = JrcCampaigns::PortfolioWindow.new(@campaign, inbox, @profile, usage).estimate(rows.pluck(:phone))
    limit = data[:limit]
    return check('red', 'Limite oficial indisponível. Atualize a consulta à Meta.') unless limit
    return check('gray', 'Sem teto numérico configurado para o portfólio.') if limit.zero?

    available = [limit - data[:used], 0].max
    level = available < data[:additional] ? 'yellow' : 'green'
    check(level, "Portfólio: #{available} de #{limit} livres · Até #{data[:additional]} novos contatos. Confira antes de enviar.")
  end

  def projected_at
    [Time.current, @campaign.scheduled_at].compact.max
  end

  def conflicts(inbox)
    at = @campaign.scheduled_at
    return unless at

    others = @account.jrc_campaigns.where(status: 'scheduled', scheduled_at: (at - 1.hour)..(at + 1.hour)).where.not(id: @campaign.id)
    count = others.count { |row| row.sending_inbox_links.any? { |link| link.inbox.id == inbox.id } }
    check('yellow', "#{count} agendamento(s) na mesma caixa em até uma hora. Confira os horários.") if count.positive?
    return if JrcCampaigns::ScheduleWindow.new(@campaign).next_time(at) == at

    check('red', 'Escolha um horário dentro da janela de envio.')
  end

  def strategy(rules, rows)
    batch = rules['batch'].to_i
    check('gray', "Limites em 24h/7d/30d: #{limits(rules)}")
    return check('gray', 'Lotes desativados. Duração conforme a capacidade do provedor.') unless batch.positive?

    waits = [(rows.size.to_f / batch).ceil - 1, 0].max
    check('yellow', "Lotes de até #{batch} · Espera mínima entre lotes no total: #{waits * rules['interval'].to_i} min.")
  end

  def limits(rules)
    rules.values_at('frequency', 'weekly', 'monthly').map { |value| value.to_i.nonzero? || 'off' }.join('/')
  end
end
