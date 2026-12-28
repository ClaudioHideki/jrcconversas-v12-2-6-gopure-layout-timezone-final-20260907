module JrcCampaigns::DraftParameters
  private

  def diagnostic_draft
    attrs = campaign_params.to_h
    %w[steps_attributes campaign_inboxes_attributes].each do |key|
      attrs[key] = Array(attrs[key]).reject { |item| item['_destroy'] }.map { |item| item.except('id') }
    end
    campaign = scope.new(attrs.except('inbox_id'))
    campaign.campaign_inboxes.each { |link| link.inbox = Current.account.inboxes.find(link.inbox_id) }
    campaign
  end
end
