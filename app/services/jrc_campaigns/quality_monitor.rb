class JrcCampaigns::QualityMonitor
  def initialize(profile)
    @profile = profile
    @account = profile.account
  end

  def refresh
    @alert = false
    @account.inboxes.where(channel_type: 'Channel::Whatsapp').find_each do |inbox|
      next unless inbox.channel.provider == 'whatsapp_cloud'

      @config = inbox.channel.provider_config
      sample = snapshot
      previous = @profile.record!(inbox, sample)
      notify_change(sample, previous)
    end
    risks = JrcCampaigns::ScheduleRisk.new(@profile).check
    self.class.alert(@account) if @alert || risks
  end

  def self.alert(account)
    supervisors = JrcContactCenter::QueueMembership.where(account_id: account.id, role: 'supervisor', active: true)
    supervisors = supervisors.where('(starts_at IS NULL OR starts_at <= now()) AND (ends_at IS NULL OR ends_at > now())')
    members = account.account_users
    ids = members.where(role: :administrator).or(members.where(id: supervisors.select(:account_user_id)))
    tokens = User.where(id: ids.select(:user_id)).pluck(:pubsub_token).compact
    ActionCableBroadcastJob.perform_later(tokens, 'campaign.quality', { account_id: account.id })
  end

  private

  def snapshot
    result = { 'at' => Time.current.to_i, 'phone_id' => @config['phone_number_id'], 'templates' => {}, 'number' => 'UNKNOWN' }
    result['number'] = color(read(result['phone_id'], '', fields: 'quality_rating')['quality_rating'])
    templates(result)
    result['waba'] = @config['business_account_id']
    result['tier'] = official_tier
    result
  rescue StandardError => e
    Rails.logger.warn("WhatsApp quality account=#{@account.id} error=#{e.class}")
    result.merge('error' => true)
  end

  def official_tier
    field = 'whatsapp_business_manager_messaging_limit'
    read(@config['business_account_id'], '', fields: field)[field]
  rescue StandardError
    nil
  end

  def templates(result)
    cursor = nil
    50.times do
      params = { fields: 'name,language,quality_score,status', limit: 100, after: cursor }.compact
      page = read(@config['business_account_id'], '/message_templates', params)
      page.fetch('data').each do |row|
        next unless row['status'] == 'APPROVED'

        score = row['quality_score']
        result['templates'][[row.fetch('name'), row.fetch('language')].join('/')] = color(score.is_a?(Hash) ? score['score'] : score)
      end
      return unless page.dig('paging', 'next')

      cursor = page.dig('paging', 'cursors', 'after').presence || raise(ArgumentError)
    end
    raise ArgumentError
  end

  def read(id, suffix, params)
    raise ArgumentError unless id.to_s.match?(/\A\d+\z/)

    url = "#{Whatsapp::CloudApiEndpoint.base_url}/#{Whatsapp::GraphApiVersion.current}/#{id}#{suffix}"
    response = HTTParty.get(url, query: params, timeout: 8, follow_redirects: false,
                                 headers: { 'Authorization' => "Bearer #{@config.fetch('api_key')}" })
    raise ArgumentError unless response.code == 200

    response.parsed_response
  end

  def color(value)
    value.in?(JrcCampaigns::HealthProfile::COLORS) ? value : 'UNKNOWN'
  end

  def notify_change(sample, previous)
    return if previous.to_h.except('at') == sample.except('at')
    missing = @profile.settings['official'] && !JrcCampaigns::TrafficGate::TIERS.key?(sample['tier'])
    return if !missing && !sample['error'] && sample['number'] == 'GREEN' && sample['templates'].values.all?('GREEN')

    @alert = true
  end
end
