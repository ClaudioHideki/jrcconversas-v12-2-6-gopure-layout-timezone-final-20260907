class JrcCampaigns::ScheduleRisk
  def initialize(profile)
    @profile = profile
  end

  def check
    changed = false
    @profile.account.jrc_campaigns.where(status: 'scheduled', delivery_channel: 'whatsapp', scheduled_at: Time.current..24.hours.from_now)
            .find_each do |campaign|
      changed = true if record(campaign)
    end
    changed
  end

  private

  def record(campaign)
    reason = risk(campaign)
    return if reason.blank?

    campaign.with_lock do
      next unless campaign.scheduled?

      data = { 'reason' => reason, 'at' => campaign.scheduled_at.to_i }
      events = campaign.events.where(event_type: 'schedule_risk')
      next if events.order(id: :desc).first&.payload == data

      events.create!(occurred_at: Time.current, payload: data)
    end
  end

  def risk(campaign)
    campaign.sending_inbox_links.each do |link|
      inbox = link.inbox
      next unless inbox.channel_type == 'Channel::Whatsapp' && inbox.channel.provider == 'whatsapp_cloud'

      campaign.steps.where(kind: 'template').find_each do |step|
        config = step.attributes.merge(step.inbox_overrides.to_h[inbox.id.to_s].to_h)
        info = { name: config['template_name'], lang_code: config['template_language'] }
        problem = JrcCampaigns::QualityPolicy.new(@profile, inbox, info).reason
        return problem if problem

        states = @profile.readings(inbox, info)
        return "Risco no agendamento: qualidade #{states.join(' / ')}." unless states.all?('GREEN')
      end
    end
    nil
  end
end
