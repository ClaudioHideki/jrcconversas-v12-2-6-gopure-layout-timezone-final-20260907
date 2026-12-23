class JrcCampaigns::TemplateRoute
  MODES = %w[cloud auto marketing].freeze

  def initialize(inbox, mode)
    @inbox = inbox
    @mode = mode || 'cloud'
  end

  def validate!(template)
    raise ArgumentError, 'Tecnologia de envio inválida.' unless MODES.include?(@mode)
    return unless @mode == 'marketing' && !marketing?(template)

    raise ArgumentError, 'Marketing Messages API exige uma caixa Cloud e um modelo aprovado da categoria Marketing.'
  end

  def resolve(template)
    validate!(template)
    return 'cloud' if @mode == 'cloud' || !marketing?(template)
    return 'marketing' if onboarded?
    return 'cloud' if @mode == 'auto'

    raise ArgumentError, 'Não foi possível confirmar a habilitação da Marketing Messages API para esta caixa.'
  end

  # Choose exactly one endpoint before attempting delivery. Never retry a
  # rejected or ambiguous POST through the other endpoint.
  def self.deliver(channel, phone, info, proxy)
    return channel.send_template(phone, info, proxy) unless info[:marketing]

    channel.provider_service.send_marketing_template(phone, info.except(:marketing), proxy)
  end

  private

  def marketing?(template)
    @inbox.channel.provider == 'whatsapp_cloud' && template['category'].to_s.casecmp?('MARKETING')
  end

  def onboarded?
    config = @inbox.channel.provider_config
    waba = config['business_account_id'].to_s
    return false unless waba.match?(/\A\d+\z/) && config['api_key'].present?

    key = ['campaign-marketing-onboarding', @inbox.account_id, @inbox.id, waba, @inbox.channel.updated_at.to_i]
    Rails.cache.fetch(key, expires_in: 5.minutes, race_condition_ttl: 5.seconds) do
      check_onboarding(waba, config['api_key'])
    end
  end

  def check_onboarding(waba, token)
    field = 'marketing_messages_onboarding_status'
    url = "#{Whatsapp::CloudApiEndpoint.base_url}/#{Whatsapp::GraphApiVersion.current}/#{waba}"
    response = HTTParty.get(url, headers: { 'Authorization' => "Bearer #{token}" }, query: { fields: field },
                                 timeout: 5, follow_redirects: false)
    return false unless response.code == 200

    body = JSON.parse(response.body)
    body.is_a?(Hash) && body[field] == 'ONBOARDED'
  rescue HTTParty::Error, JSON::ParserError, SocketError, SystemCallError, Timeout::Error, IOError, OpenSSL::SSL::SSLError
    false
  end
end
