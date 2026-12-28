module JrcCampaigns::TrafficActions
  private

  def missing_media?(error)
    !@provider_attempted && error.model == 'JrcCampaigns::MediaAsset'
  end

  def check_traffic(delivery, info)
    JrcCampaigns::OfferDeadline.decision(campaign, info) || JrcCampaigns::TrafficGate.new(recipient, delivery, info).reserve
  end

  def last_check(info)
    deadline = JrcCampaigns::OfferDeadline.decision(campaign, info)
    return deadline if deadline

    profile = JrcCampaigns::HealthProfile.find_by(account_id: campaign.account_id)
    return unless profile

    reason = JrcCampaigns::QualityPolicy.new(profile, inbox, info).reason
    [:pause, reason] if reason
  end

  def handle_limit(delivery, action, value)
    @deferred_for_campaign_state = true
    case action
    when :skip
      skip_delivery(delivery, value)
    when :pause
      paused = JrcCampaigns::MediaGuard.pause!(campaign, delivery, recipient, value)
      JrcCampaigns::QualityMonitor.alert(campaign.account) if paused
    when :wait
      defer_until(delivery, JrcCampaigns::ScheduleWindow.new(campaign).next_time(value))
    end
    nil
  end

  def defer_or_skip_promotion(delivery)
    return true if defer_for_campaign_state(delivery) || defer_for_send_window(delivery)

    expired = campaign.sequence_expired? || campaign.approval_expires_at&.past?
    return false unless expired || eligibility.rejection_reason.present?

    @deferred_for_campaign_state = true
    skip_delivery(delivery, 'Janela encerrada ou promoções recusadas.')
    true
  end
end
