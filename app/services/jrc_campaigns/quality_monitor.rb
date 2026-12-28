class JrcCampaigns::QualityMonitor
  class QueryError < StandardError; end

  def self.before_launch(campaign)
    return unless campaign.whatsapp?

    profile = JrcCampaigns::HealthProfile.find_by(account: campaign.account)
    return unless profile&.settings&.fetch('monitor', false)

    ids = campaign.sending_inbox_links.map { |link| link.inbox.id }
    new(profile).refresh(mode: :launch, boxes: ids)
  end

  def initialize(profile)
    @profile = profile
    @account = profile.account
  end

  def refresh(periodic: false, mode: nil, boxes: nil)
    @catalogs = {}
    @retry_after = nil
    @alert = false
    @cadence = JrcCampaigns::QualityCadence.new(@profile)
    mode ||= periodic ? :periodic : :manual
    refresh_boxes(boxes, mode)
    risks = mode != :launch && JrcCampaigns::ScheduleRisk.new(@profile).check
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

  def refresh_boxes(boxes, mode)
    scope = @account.inboxes.where(channel_type: 'Channel::Whatsapp')
    scope = scope.where(id: boxes) if boxes
    scope.find_each do |inbox|
      next unless inbox.channel&.provider == 'whatsapp_cloud'

      refresh_box(inbox, mode)
      break if @retry_after
    end
  end

  def refresh_box(inbox, mode)
    connection = JrcCampaigns::HealthProfile.connection
    key = -inbox.id.to_i
    locked = connection.select_value("SELECT pg_try_advisory_lock(#{key})")
    return unless locked && @cadence.due?(inbox, mode)

    @profile.reload
    collect(inbox) if @cadence.due?(inbox, mode)
  ensure
    connection.execute("SELECT pg_advisory_unlock(#{key})") if locked
  end

  def collect(inbox)
    @config = inbox.channel.provider_config
    sample = snapshot
    sample['waba'] = @config['business_account_id']
    previous = @profile.samples.dig(inbox.id.to_s, 0)
    sample['failures'] = previous.to_h['failures'].to_i + 1 if sample['error']
    sample['retry_after'] = @retry_after if @retry_after
    sample['activity'] = activity(inbox)
    notify_change(sample, @profile.record!(inbox, sample))
  end

  def activity(inbox)
    JrcCampaigns::QualityActivity.new(inbox).summary
  rescue StandardError => e
    Rails.logger.warn("WhatsApp activity inbox=#{inbox.id} error=#{e.class}")
    nil
  end

  def snapshot
    result = { 'at' => Time.current.to_f, 'phone_id' => @config['phone_number_id'], 'templates' => {}, 'details' => {}, 'number' => 'UNKNOWN' }
    phone = read(result['phone_id'], '', fields: 'quality_rating,status')
    result['number'] = color(phone['quality_rating'])
    result['status'] = phone['status'].presence || 'UNKNOWN'
    key = @config.values_at('business_account_id', 'api_key')
    result.merge!(@catalogs[key] ||= fetch_catalog)
    result
  rescue StandardError => e
    Rails.logger.warn("WhatsApp quality account=#{@account.id} error=#{e.class}")
    reason = e.is_a?(QueryError) ? e.message : 'Consulta incompleta. Verifique a conexão com a Meta.'
    result.merge('error' => true, 'reason' => reason, 'number' => result['number'] == 'RED' ? 'RED' : 'UNKNOWN')
  end

  def fetch_catalog
    data = { 'templates' => {}, 'details' => {} }
    templates(data)
    data.merge('tier' => official_tier)
  end

  def official_tier
    field = 'whatsapp_business_manager_messaging_limit'
    read(@config['business_account_id'], '', fields: field)[field]
  rescue StandardError
    raise if @retry_after

    nil
  end

  def templates(result)
    cursor = nil
    50.times do
      params = { fields: 'name,language,quality_score,status,category', limit: 100, after: cursor }.compact
      page = read(@config['business_account_id'], '/message_templates', params)
      page.fetch('data').each { |row| store_template(result, row) }
      return unless page.dig('paging', 'next')

      cursor = page.dig('paging', 'cursors', 'after').presence || raise(ArgumentError)
    end
    raise ArgumentError
  end

  def store_template(result, row)
    key = [row.fetch('name'), row.fetch('language')].join('/')
    score = row['quality_score']
    result['templates'][key] = color(score.is_a?(Hash) ? score['score'] : score)
    result['details'][key] = row.slice('category', 'status')
  end

  def read(id, suffix, params)
    raise ArgumentError unless id.to_s.match?(/\A\d+\z/)

    url = "#{Whatsapp::CloudApiEndpoint.base_url}/#{Whatsapp::GraphApiVersion.current}/#{id}#{suffix}"
    response = HTTParty.get(url, query: params, timeout: 8, follow_redirects: false,
                                 headers: { 'Authorization' => "Bearer #{@config.fetch('api_key')}" })
    @retry_after = [response.headers['retry-after'].to_i, 60].max if response.code == 429
    raise QueryError, error_reason(response) unless response.code == 200

    response.parsed_response
  end

  def error_reason(response)
    code = response.parsed_response.dig('error', 'code')
    return 'Token inválido ou expirado.' if response.code == 401 || code == 190
    return 'Permissão insuficiente.' if response.code == 403 || [10, 200].include?(code)

    "Falha na consulta à Meta (HTTP #{response.code})."
  end

  def color(value)
    value.in?(JrcCampaigns::HealthProfile::COLORS) ? value : 'UNKNOWN'
  end

  def notify_change(sample, previous)
    @alert = true if @profile.alertable?(sample, previous)
  end
end
