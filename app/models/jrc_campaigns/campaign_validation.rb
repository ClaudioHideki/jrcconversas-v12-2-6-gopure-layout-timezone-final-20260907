module JrcCampaigns::CampaignValidation
  private

  def pause_locked!
    ensure_status!('running', 'scheduled')
    update!(status: 'paused', paused_at: Time.current)
  end

  def sender_error(connectors, brokers)
    return 'Caixa remetente não autorizada para esta conta e canal.' unless sending_inbox_links.all? { |link| accepts_sending_inbox?(link.inbox) }

    connector_error(connectors, brokers)
  end

  def connector_error(connectors, brokers)
    return 'Use campanhas separadas para Broker, Evolution e WhatsApp oficial.' if brokers.any? && sending_inbox_links.size != brokers.size
    return 'Use campanhas separadas para Evolution Demo e WhatsApp oficial.' if connectors.any? && sending_inbox_links.size != connectors.size
    return if connectors.empty? && brokers.empty?

    connector_step_error(connectors)
  end

  def connector_step_error(connectors)
    return 'Templates Meta exigem uma caixa WhatsApp oficial.' if steps.any? { |step| step.kind == 'template' }
    return unless connectors.any? && delay_min_seconds < connectors.map(&:min_interval_seconds).max

    'O intervalo da campanha Evolution deve respeitar o mínimo configurado para a caixa.'
  end

  def legacy_inbox_belongs_to_account
    errors.add(:inbox, 'deve pertencer à mesma conta') if inbox && inbox.account_id != account_id
  end

  def ensure_status!(*allowed)
    return if status.in?(allowed)

    errors.add(:status, "não permite esta ação no estado #{status}")
    raise ActiveRecord::RecordInvalid, self
  end

  def delay_range_is_valid
    return unless delay_min_seconds && delay_max_seconds
    return if delay_max_seconds >= delay_min_seconds

    errors.add(:delay_max_seconds, 'deve ser maior ou igual ao intervalo mínimo')
  end

  def sending_window_is_valid
    window = sending_window.to_h.with_indifferent_access
    validate_window_zone(window)
    validate_window_days(window)
    validate_window_times(window)
  end

  def validate_window_zone(window)
    return if window[:timezone].blank?

    begin
      TZInfo::Timezone.get(window[:timezone])
    rescue TZInfo::InvalidTimezoneIdentifier
      errors.add(:sending_window, 'deve usar um identificador IANA de fuso horário válido')
    end
  end

  def validate_window_days(window)
    days = Array(window[:days]).map(&:to_i)
    errors.add(:sending_window, 'deve ter pelo menos um dia permitido') if days.empty?
    errors.add(:sending_window, 'contém um dia inválido') if days.any? { |day| !day.between?(0, 6) }
  end

  def validate_window_times(window)
    start_time = window[:start].to_s
    end_time = window[:end].to_s
    valid_time = /\A(?:[01]\d|2[0-3]):[0-5]\d\z/
    unless start_time.match?(valid_time) && end_time.match?(valid_time)
      errors.add(:sending_window, 'possui horário inválido')
      return
    end

    errors.add(:sending_window, 'deve terminar depois do horário inicial') if end_time <= start_time
  end

  def recurrence_is_valid
    config = recurrence_config.to_h.with_indifferent_access
    kind = config[:type].presence || 'none'
    unless JrcCampaigns::Campaign::RECURRENCES.include?(kind)
      errors.add(:recurrence_config, 'possui recorrência inválida')
      return
    end

    return unless kind == 'custom' && config[:interval_days].to_i <= 0

    errors.add(:recurrence_config, 'deve informar um intervalo em dias maior que zero')
  end

  def audience_changed?
    new_record? || will_save_change_to_audience_type? || will_save_change_to_audience_config? ||
      will_save_change_to_inbox_id? || will_save_change_to_delivery_channel?
  end

  def refresh_estimated_recipients
    # Resolve the changing audience once at review, not for every future calendar entry.
    return if sequence_stage?

    entries = JrcCampaigns::AudienceResolver.new(self).entries
    unless JrcCampaigns::AudienceConfirmation.new(self).valid_entries?(entries)
      errors.add(:base, JrcCampaigns::AudienceConfirmation::MESSAGE)
      throw :abort
    end
    self.estimated_recipients = entries.size
    self.metadata = metadata.to_h.merge('audience_baseline' => JrcCampaigns::AudienceConfirmation.rows_for(entries, delivery_channel))
  end

  def audience_confirmation_is_valid
    previous = audience_config_in_database.to_h['selection_confirmation']
    return if previous.blank? && audience_config['selection_confirmation'].blank?

    entries = JrcCampaigns::AudienceResolver.new(self).entries
    return if audience_config['selection_confirmation'].present? && JrcCampaigns::AudienceConfirmation.new(self).valid_entries?(entries)

    errors.add(:base, JrcCampaigns::AudienceConfirmation::MESSAGE)
  end
end
