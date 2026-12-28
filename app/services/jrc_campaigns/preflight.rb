class JrcCampaigns::Preflight
  ACTIVE_FLAGS = [false, 'false', '0', 0].freeze

  def initialize(campaign)
    @campaign = campaign
  end

  def check!(workers: true)
    @campaign.ensure_approved!
    check_window
    JrcCampaigns::MediaGuard.check!(@campaign)
    JrcCampaigns::QualityPolicy.check!(@campaign)
    verify_catalog
    return true unless workers
    return true if low_worker?

    raise JrcCampaigns::ScheduleGuard::Closed, 'Nenhum worker ativo na fila low. Confira o Sidekiq.'
  end

  def record(label)
    check!
    save(label, nil)
  rescue StandardError => e
    save(label, JrcCampaigns::LaunchFailure.message(e))
  end

  private

  def low_worker?
    Sidekiq::ProcessSet.new.any? do |worker|
      ACTIVE_FLAGS.include?(worker['quiet']) && Array(worker['queues']).include?('low')
    end
  rescue Redis::BaseError, RedisClient::Error, SocketError, Timeout::Error
    raise JrcCampaigns::ScheduleGuard::Closed, 'Não foi possível consultar o Redis. Confira a conexão com o Sidekiq.'
  end

  def save(label, reason)
    @campaign.events.create!(event_type: 'preflight', occurred_at: Time.current,
                             payload: { checkpoint: label, reason: reason, scheduled_at: @campaign.scheduled_at.to_i })
    JrcCampaigns::LaunchFailure.alert(@campaign, 'preflight_failed', reason) if reason
    reason
  end

  def check_window
    return unless @campaign.scheduled_at

    at = @campaign.scheduled_at
    return if JrcCampaigns::ScheduleWindow.new(@campaign).next_time(at) == at

    raise JrcCampaigns::ScheduleGuard::Closed, 'Agendamento fora da janela. Reagende.'
  end

  def verify_catalog
    return unless @campaign.whatsapp? && @campaign.steps.exists?(kind: 'template')

    @campaign.sending_inbox_links.each do |link|
      channel = link.inbox.channel
      next unless channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'

      raise JrcCampaigns::ScheduleGuard::Closed, 'Confira as credenciais da caixa.' if channel.provider_config.to_h['api_key'].blank?

      catalog = channel.provider_service.load_templates!
      JrcCampaigns::ApprovalService.new(@campaign).verify_catalog!(link.inbox, catalog)
    end
  end
end
