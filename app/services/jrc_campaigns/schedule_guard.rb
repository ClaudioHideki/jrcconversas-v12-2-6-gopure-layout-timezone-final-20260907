class JrcCampaigns::ScheduleGuard
  class Closed < StandardError; end

  def self.check!(campaign, now = Time.current, manual: false)
    at = campaign.scheduled_at
    raise Closed, 'O agendamento ainda não começou.' if at > now
    raise Closed, 'Oferta encerrada. Revise a data.' if campaign.sequence_expired?

    if !manual && !campaign.sequence_stage? && now > at + 15.minutes
      raise Closed,
            'Atraso superior a 15 minutos. Reagende ou confirme o início agora.'
    end

    zone = campaign.sending_window.to_h['timezone'].presence || 'America/Sao_Paulo'
    if manual && at.in_time_zone(zone).to_date != now.in_time_zone(zone).to_date
      raise Closed, 'Data da campanha encerrada. Reagende e revise a oferta.'
    end

    window = JrcCampaigns::ScheduleWindow.new(campaign)
    return if window.next_time(now) == now && window.next_time(at) == at

    raise Closed, 'Fora da janela autorizada. Revise os horários.'
  end
end
