class JrcCampaigns::SequenceBuilder
  ZONE = ActiveSupport::TimeZone['America/Sao_Paulo']
  LABELS = { 'invite' => 'Véspera', 'open' => 'No ar', 'last' => 'Últimos minutos', 'live' => 'Live' }.freeze

  def initialize(sequence, user)
    @sequence = sequence
    @user = user
  end

  def save!(only: nil)
    sequence.transaction do
      unless inbox.channel.is_a?(Channel::Whatsapp) && inbox.channel.provider == 'whatsapp_cloud'
        raise ArgumentError, 'Selecione uma caixa oficial do WhatsApp Cloud.'
      end

      sequence.save!
      batches(only) do |indices|
        prepare_batch(indices)
        yield indices.last + 1 if block_given?
      end
    end
  end

  private

  attr_reader :sequence, :user

  delegate :settings, :inbox, to: :sequence

  def prepare_batch(indices)
    @batch = JrcCampaigns::SequenceBatch.new if indices.size > 1 && sequence.offers.size > 60
    indices.each { |index| prepare(sequence.offers.fetch(index), index) }
    @batch&.flush
  ensure
    @batch = nil
  end

  def batches(only, &)
    indices = only.nil? ? (0...sequence.offers.length) : [only]
    indices.each_slice(JrcCampaigns::SequenceImport::SIZE, &)
  end

  def at(date, clock)
    raise ArgumentError, 'Confira os horários (HH:MM).' unless clock.to_s.match?(/\A(?:[01]\d|2[0-3]):[0-5]\d\z/)

    ZONE.local(date.year, date.month, date.day, *clock.split(':').map(&:to_i))
  end

  def prepare(offer, index)
    return if existing_indices.include?(index.to_s)

    date = Date.iso8601(offer['date'].to_s)
    start = at(date, offer['start'])
    finish = at(date, offer['end'])
    raise ArgumentError, 'O fim deve ser depois do início.' unless finish > start
    return if offer['product'].blank? || offer['url'].blank?

    schedule(offer, index, date, start, finish)
  rescue Date::Error
    raise ArgumentError, "Oferta #{index + 1}: data inválida."
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    raise ArgumentError, "Oferta #{index + 1}: #{e.message}"
  end

  def existing_indices
    @existing_indices ||= sequence.campaigns.distinct.pluck(Arel.sql("metadata ->> 'offer_index'")).to_set
  end

  def schedule(offer, index, date, start, finish)
    raise ArgumentError, 'Nome de produto inválido.' if offer['product'].match?(/[{}\r\n]/)

    url!(offer['url'])
    invitation = at(date - 1, settings['time'])
    stage(offer, index, 'invite', invitation, [start, invitation.end_of_day].min)
    last = last_stage(offer, index, start, finish)
    stage(offer, index, 'open', start, last)
    return if offer['live'].blank?

    url!(offer['instagram'])
    stage(offer, index, 'live', at(date, offer['live']), finish)
  end

  def last_stage(offer, index, start, finish)
    return finish if settings.dig('last', 'name').blank?

    minutes = Integer(settings['minutes'].to_s, 10)
    last = finish - minutes.minutes
    raise ArgumentError, 'Confira a antecedência do último aviso.' unless last > start && last < finish

    stage(offer, index, 'last', last, finish)
    last
  end

  def url!(url)
    uri = URI.parse(url.to_s)
    return if uri.is_a?(URI::HTTPS) && uri.host.present? && !uri.userinfo && url.exclude?('{')

    raise ArgumentError, 'Informe um link HTTPS válido.'
  rescue URI::InvalidURIError
    raise ArgumentError, 'Confira o endereço da oferta ou da live.'
  end

  def stage(offer, index, phase, time, deadline)
    raise ArgumentError, 'Confira a janela da etapa.' if time >= deadline

    campaign = build_campaign(offer, index, phase, time, deadline)
    link = JrcCampaigns::CampaignInbox.new(campaign: campaign, inbox: inbox, position: 0, weight: 1, enabled: true)
    step = build_step(campaign, offer, phase)
    return @batch.add(campaign, link, step) if @batch

    campaign.save!
    link.save!
    step.save!
  end

  def build_campaign(offer, index, phase, time, deadline)
    JrcCampaigns::Campaign.new(
      account: sequence.account,
      name: [sequence.name, offer['date'], offer['product'], LABELS.fetch(phase)].join(' · '),
      created_by: user, inbox: inbox, trigger_type: 'scheduled', scheduled_at: time, delivery_channel: 'whatsapp',
      audience_type: 'sanitized_list', audience_config: { sanitized_list_id: sequence.list_id },
      metadata: stage_metadata(index, phase, deadline),
      delay_min_seconds: 0, delay_max_seconds: 0, recurrence_config: { type: 'none' },
      sending_window: { timezone: ZONE.name, days: (0..6).to_a, start: '00:00', end: '23:59' }
    )
  end

  def stage_metadata(index, phase, deadline)
    data = { 'sequence_id' => sequence.id, 'offer_index' => index, 'phase' => phase, 'expires_at' => deadline.iso8601 }
    data['large_calendar'] = true if sequence.offers.length > 60
    data
  end

  def selected_template(config)
    Array(inbox.channel.message_templates).find do |item|
      item['name'] == config['name'] && item['language'] == config['language']
    end
  end

  def build_step(campaign, offer, phase)
    config = settings[phase].to_h
    template = selected_template(config)
    raise ArgumentError, "Selecione o modelo de #{LABELS[phase]}." unless template

    step = JrcCampaigns::Step.new(campaign: campaign, kind: 'template', position: 0, template_name: template['name'],
                                  template_language: template['language'], template_namespace: template['namespace'],
                                  template_params: { processed_params: parameters(template, offer, phase, config),
                                                     whatsapp_api: settings['whatsapp_api'] }.compact)
    JrcCampaigns::TemplateConfiguration.new(inbox: inbox, step: step.attributes).validate!
    step
  end

  def parameters(template, offer, phase, config)
    parts = template['components'].index_by { |item| item['type'].downcase }
    result = { 'body' => body_values(parts.dig('body', 'text').to_s, offer, config, phase) }
    if config['asset'].present?
      asset = sequence.account.jrc_campaign_media_assets.find(config['asset'])
      result['header'] = { media_asset_id: asset.id, media_type: asset.kind }
    end
    buttons = Array(parts.dig('buttons', 'buttons'))
    if phase == 'invite'
      validate_invite!(buttons)
    else
      result['buttons'] = url_buttons(buttons, phase == 'live' ? offer['instagram'] : offer['url'])
    end
    result
  end

  def body_values(text, offer, config, phase)
    text.scan(/\{\{\s*(\w+)\s*\}\}/).flatten.uniq.to_h do |key|
      field = config["v#{key}"]
      value = field == 'name' ? '{{nome}}' : offer.slice('product', 'start', 'end', 'price', 'original', 'live')[field]
      raise ArgumentError, "Preencha a variável #{key} de #{LABELS[phase]}." if value.blank? || (field != 'name' && value.match?(/[{}\r\n]/))

      [key, value]
    end
  end

  def validate_invite!(buttons)
    texts = buttons.select { |b| b['type'] == 'QUICK_REPLY' }.map { |b| JrcCampaigns::SequenceReply.normalize(b['text']) }
    unless texts.include?('quero ser avisado') && texts.include?('parar promocoes')
      raise ArgumentError, 'A véspera exige Quero ser avisado e Parar promoções.'
    end
    raise ArgumentError, 'Use o link de compra somente durante a oferta.' if buttons.any? { |b| b['type'] == 'URL' }
  end

  def url_buttons(buttons, url)
    raise ArgumentError, 'O modelo deve ter um botão de link.' unless buttons.one? { |b| b['type'] == 'URL' }

    buttons.map do |button|
      next unless button['type'] == 'URL'
      next if button['url'] == url

      url_parameter(button, url)
    end
  end

  def url_parameter(button, url)
    prefix = button['url'].to_s.delete_suffix('{{1}}')
    unless prefix != button['url'] && prefix.match?(%r{\Ahttps://[^/]+/}) && url.start_with?(prefix)
      raise ArgumentError, 'O link não corresponde ao botão aprovado pela Meta.'
    end

    { type: 'url', parameter: url.delete_prefix(prefix) }
  end
end
