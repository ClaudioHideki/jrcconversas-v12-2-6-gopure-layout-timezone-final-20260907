# R8 advertises a same-day live. Never infer deadlines from unrelated template text.
class JrcCampaigns::OfferDeadline
  def self.decision(campaign, info, now = Time.current)
    return unless info[:name] == 'oferta_relmpago_r8' && campaign.scheduled_at

    zone = ActiveSupport::TimeZone[campaign.sending_window['timezone'].presence || 'UTC']
    body = Array(info[:parameters]).map(&:with_indifferent_access).find { |part| part[:type] == 'body' }
    value = body&.dig(:parameters, 6, :text).to_s.strip
    clock = /\A([01]?\d|2[0-3])(?:h|:)([0-5]\d)?\z/i.match(value)
    return [:pause, 'Confira o fuso e o horário final da oferta R8.'] unless zone && clock && !value.end_with?(':')

    date = campaign.scheduled_at.in_time_zone(zone).to_date
    deadline = zone.local(date.year, date.month, date.day, clock[1].to_i, clock[2].to_i)
    [:pause, 'Oferta R8 encerrada. Revise a campanha antes de reagendar.'] if now >= deadline
  end
end
