class JrcCampaigns::QualityPolicy
  def self.check!(campaign)
    return unless campaign.whatsapp?

    profile = JrcCampaigns::HealthProfile.find_by(account_id: campaign.account_id)
    return unless profile

    campaign.sending_inbox_links.each do |link|
      inbox = link.inbox
      next unless inbox.channel.is_a?(Channel::Whatsapp) && inbox.channel.provider == 'whatsapp_cloud'

      check_steps!(profile, campaign, inbox)
    end
  end

  def self.check_steps!(profile, campaign, inbox)
    campaign.steps.find_each do |step|
      config = step.attributes.merge(step.inbox_overrides.to_h[inbox.id.to_s].to_h)
      reason = new(profile, inbox, name: config['template_name'], lang_code: config['template_language']).reason
      raise JrcCampaigns::ScheduleGuard::Closed, reason if reason
    end
  end

  def initialize(profile, inbox, info, signals = nil)
    @signals = signals
    @profile = profile
    @inbox = inbox
    @key = [info[:name], info[:lang_code]].join('/')
    @sample = profile.samples.dig(inbox.id.to_s, 0)
    @colors = profile.readings(inbox, info)
    @rules = profile.rules_for(inbox)
  end

  def pilot?
    @rules['monitor'] && @profile.fresh?(@sample, @inbox) && @colors.last == 'UNKNOWN' && @sample.dig('details', @key, 'status') == 'APPROVED'
  end

  def internal_signal
    return unless @rules['internal_guard'] && @key != '/'

    @signals ||= JrcCampaigns::QualityHistory.signals(@inbox)
    @signals.fetch(@key, 'UNKNOWN')
  end

  def caution?
    @colors.include?('YELLOW') || internal_signal == 'YELLOW'
  end

  def reason
    if @rules['monitor']
      problem = number_problem || template_problem
      return problem if problem
      return 'Limite oficial indisponível. Atualize a consulta à Meta.' if missing_limit?
    end
    flagged = @colors & Array(@rules['pause'])
    return "Proteção de qualidade WhatsApp: #{flagged.join(', ')}" if flagged.any?

    "JRC bloqueou #{@key} por recusa registrada nos últimos 7 dias. Revise antes de retomar." if internal_signal == 'RED'
  end

  private

  def missing_limit?
    @rules['official'] && !JrcCampaigns::TrafficGate::TIERS.key?(@profile.tier(@inbox))
  end

  def number_problem
    return "Número da caixa #{@inbox.id} em vermelho. Revise antes de retomar." if @colors.first == 'RED'
    return stale_reason unless @profile.fresh?(@sample, @inbox)

    status = @sample['status']
    return unknown_reason if status.blank? || status == 'UNKNOWN'

    "Caixa #{@inbox.id} sem conexão confirmada (#{status})." unless status == 'CONNECTED'
  end

  def stale_reason
    previous = @profile.samples.fetch(@inbox.id.to_s, []).find do |row|
      (!row['error'] || row['number'] == 'RED') && @profile.matches_channel?(row, @inbox)
    end
    return unknown_reason unless previous && critical?(previous)

    'Dados desatualizados após leitura crítica. Atualize a consulta à Meta antes de retomar.'
  end

  def critical?(previous)
    status = previous.dig('details', @key, 'status')
    previous['number'] == 'RED' || previous.dig('templates', @key) == 'RED' || %w[PAUSED DISABLED REJECTED].include?(status)
  end

  def unknown_reason
    return unless Array(@rules['pause']).include?('UNKNOWN')

    @sample&.fetch('reason', nil) || 'Dados ausentes ou desatualizados. Atualize a consulta à Meta.'
  end

  def template_problem
    return if @key == '/'
    return unless @profile.fresh?(@sample, @inbox)
    return "Modelo #{@key} em vermelho. Revise antes de retomar." if @colors.last == 'RED'

    status = @sample.dig('details', @key, 'status')
    return unknown_reason if status.blank? || status == 'UNKNOWN'

    "Modelo #{@key} indisponível (#{status})." unless status == 'APPROVED'
  end
end
