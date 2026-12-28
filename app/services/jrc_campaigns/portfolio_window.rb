class JrcCampaigns::PortfolioWindow
  def initialize(campaign, inbox, profile, deliveries)
    @campaign = campaign
    @inbox = inbox
    @profile = profile
    @rules = profile.rules_for(inbox)
    @deliveries = deliveries
  end

  def decision(phone)
    limit = capacity
    return [:pause, 'Limite oficial indisponível ou desatualizado. Consulte a Meta antes de retomar.'] if limit.nil?
    return unless limit.positive?
    return if used.include?(key(phone))

    [:pause, 'Limite compartilhado de contatos da conta em 24 horas atingido.'] if used.size >= limit
  end

  def estimate(phones)
    new_contacts = phones.to_set { |phone| key(phone) } - used
    { limit: capacity, used: used.size, additional: new_contacts.size }
  end

  private

  def key(phone)
    JrcCampaigns::Response.phone_forms(phone).last
  end

  def contacts
    @contacts ||= JrcCampaigns::Recipient.where(campaign: @campaign.account.jrc_campaigns.where(delivery_channel: 'whatsapp'))
  end

  def used
    @used ||= portfolio_contacts.where(id: @deliveries.select(:recipient_id)).distinct.pluck(:phone_number).compact.to_set { |phone| key(phone) }
  end

  def portfolio_contacts
    raw_mapping = ENV['JRC_CAMPAIGN_PORTFOLIOS'].presence
    return contacts unless raw_mapping

    groups = portfolio_mapping(raw_mapping)
    waba = @inbox.channel.provider_config['business_account_id'].to_s
    group = groups[waba]
    return contacts if group.blank?

    excluding_other_groups(groups, group)
  rescue JSON::ParserError, TypeError, NoMethodError
    contacts
  end

  def portfolio_mapping(raw_mapping)
    groups = JSON.parse(raw_mapping).fetch(@campaign.account_id.to_s, {})
    return {} unless groups.is_a?(Hash)
    return {} unless groups.all? { |id, value| id.match?(/\A\d+\z/) && value.is_a?(String) && value.present? }

    groups
  end

  def excluding_other_groups(groups, group)
    # Count unmapped or disconnected senders conservatively, never across tenants.
    others = @campaign.account.inboxes.where(channel_type: 'Channel::Whatsapp').includes(:channel).select do |box|
      key = box.channel&.provider_config.to_h['business_account_id'].to_s
      groups[key].present? && groups[key] != group
    end
    contacts.where.not(inbox_id: others.map(&:id)).or(contacts.where(inbox_id: nil))
  end

  def capacity
    local = [@profile.settings['portfolio'].to_i, @rules['portfolio'].to_i].select(&:positive?).min || 0
    return local unless @rules['official']

    tier = JrcCampaigns::TrafficGate::TIERS[@profile.tier(@inbox)]
    return unless tier

    [local, tier].select(&:positive?).min || 0
  end
end
