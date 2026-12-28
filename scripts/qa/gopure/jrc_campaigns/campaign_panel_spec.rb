require 'rails_helper'

RSpec.describe JrcCampaigns::Campaign, type: :request do
  def mock_health(template)
    headers = { 'Content-Type' => 'application/json' }
    root = "#{Whatsapp::CloudApiEndpoint.base_url}/#{Whatsapp::GraphApiVersion.current}"
    stub_request(:get, "#{root}/80801").with(query: { fields: 'quality_rating,status' }).to_return(
      *%w[RED YELLOW GREEN].map { |color| { body: { quality_rating: color, status: 'CONNECTED' }.to_json, headers: headers } }
    )
    field = 'whatsapp_business_manager_messaging_limit'
    stub_request(:get, "#{root}/6601").with(query: { fields: field }).to_return(body: { field => 'TIER_2K' }.to_json, headers: headers)
    template.merge!('category' => 'MARKETING', 'quality_score' => { 'score' => 'GREEN' })
  end

  it 'exercises campaign APIs in a rolled back transaction' do
    raise unless Rails.env.test? && ActiveRecord::Base.connection.current_database == 'campaign_recovery_gopure_test'

    account = create(:account)
    account.enable_features!('jrc_campaigns')
    user = create(:user, account: account, role: :administrator)
    inbox = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    inbox.update!(name: 'WhatsApp QA 0801')
    body = { 'type' => 'BODY', 'text' => 'Convite de teste' }
    template = { 'name' => 'approved', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => [body] }
    mock_health(template)
    inbox.channel.update!(message_templates: [template], provider_config: {
                            'api_key' => 'synthetic', 'phone_number_id' => '80801', 'business_account_id' => '6601'
                          })

    stub_request(:get, %r{graph.facebook.com/.*/message_templates})
      .to_return(body: { data: [template, template.merge('name' => 'legacy', 'status' => 'PAUSED', 'quality_score' => 'RED'),
                                template.merge('name' => 'offer_v2', 'quality_score' => 'UNKNOWN')] }.to_json,
                 headers: { 'Content-Type' => 'application/json' })
    bot = create(:agent_bot, name: 'Mochi QA', account: account, outgoing_url: 'https://mochi.example.test/webhook')
    binding = create(:agent_bot_inbox, inbox: inbox, agent_bot: bot)
    base = "/api/v1/accounts/#{account.id}/jrc_campaigns/campaigns"
    headers = user.create_new_auth_token
    $stdout.sync = true
    puts '@@READY'
    campaign = nil
    while (line = $stdin.gets)
      op, url, arg = JSON.parse(line)
      raise unless %w[get post put patch delete].include?(op)

      path = url.sub(%r{^/api/v1/accounts/2/}, "/api/v1/accounts/#{account.id}/")
      raise unless path.start_with?("/api/v1/accounts/#{account.id}/jrc_campaigns")

      travel 6.seconds if path.end_with?('/health/refresh')
      public_send(op, path, params: arg || {}, headers: headers.dup, as: :json)
      if path == base && op == 'post' && response.status == 201
        campaign = account.jrc_campaigns.find(response.parsed_body['id'])
        account.jrc_campaign_blacklists.create!(phone_number: '+5511999998880')
      end
      puts "@@#{[response.status, response.parsed_body].to_json}"
    end
    expect(campaign.reload.estimated_recipients).to eq(3)
    expect(binding.reload).to be_active
    expect(binding.attributes.values_at('account_id', 'inbox_id', 'agent_bot_id')).to eq([account.id, inbox.id, bot.id])
    expect(campaign.reload.status).to eq('scheduled')
    expect(campaign.sent_count).to eq(0)
    expect(campaign.scheduled_at.in_time_zone('America/Sao_Paulo').hour).to eq(15)
  end
end
