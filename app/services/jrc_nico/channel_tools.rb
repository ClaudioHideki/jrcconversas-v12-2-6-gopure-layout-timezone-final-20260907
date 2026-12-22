module JrcNico::ChannelTools
  def list_campaigns
    @account.jrc_campaigns.order(updated_at: :desc).limit(20).map { |c| c.slice(:id, :name, :status, :review_digest, :review_snapshot, :approved_at) }
  end

  def create_campaign
    inbox = @account.inboxes.find(@args.fetch('inbox_id'))
    raise Pundit::NotAuthorizedError unless @access.inbox_visible?(inbox)

    campaign = @account.jrc_campaigns.create!(@args.merge(created_by: @user, trigger_type: 'manual', audience_type: 'all_contacts'))
    record_result(campaign, 'Rascunho criado; revise público, consentimentos e conteúdo antes de aprovar', 'jrc_campaigns_index')
  end

  def campaign_action
    campaign = @account.jrc_campaigns.find(@args.fetch('campaign_id'))
    actions = { 'request_review' => :request_review!, 'launch' => :launch!, 'pause' => :pause!, 'resume' => :resume!, 'cancel' => :cancel! }
    method = actions.fetch(@args.fetch('action')) { raise ArgumentError, 'Ação de campanha não permitida.' }
    campaign.public_send(method)
    record_result(campaign.reload, 'Estado da campanha atualizado', 'jrc_campaigns_index')
  end

  def campaign_report
    JrcCampaigns::ReportService.new(@account.jrc_campaigns.find(@args.fetch('campaign_id')), page: 1, per_page: 20).as_json
  end

  def operational_report
    conversations = @access.conversations
    result = { conversations: conversations.group_by(&:status).transform_values(&:length),
               scope: 'Até 200 conversas recentes visíveis ao operador', measured_at: Time.current.iso8601 }
    result[:activities] = @access.crm_scope(JrcCrm::Activity, owner: :user_id).group(:status).count if @access.crm?
    result
  end

  def channel_status
    { inboxes: @account.inboxes.select { |i| @access.inbox_visible?(i) }.map { |i| i.slice(:id, :name, :channel_type) },
      sip_configured: SipCredential.exists?(account_id: @account.id, user_id: @user.id, enabled: true),
      video_configured: VideoConferenceSetting.where(account_id: @account.id, user_id: @user.id).where.not(moderator_url: [nil, '']).exists? }
  end

  def call_contact
    contact = @access.contact(@args.fetch('contact_id'))
    raise ArgumentError, 'O contato não tem telefone cadastrado.' if contact.phone_number.blank?
    raise ArgumentError, 'Configure e habilite seu ramal antes de ligar.' unless channel_status[:sip_configured]

    { browser_action: 'sip_call', contact_id: contact.id, name: contact.name, phone_number: contact.phone_number,
      message: 'Destinatário validado. Inicie a ligação nesta aba.' }
  end

  def call_control
    raise ArgumentError, 'Controle inválido.' unless %w[answer reject hangup mute unmute hold unhold transfer].include?(@args['action'])
    raise ArgumentError, 'Informe o destino da transferência.' if @args['action'] == 'transfer' && @args['destination'].blank?

    { browser_action: 'sip_control', **@args.symbolize_keys }
  end

  def open_video
    raise ArgumentError, 'Configure sua sala de videoconferência antes de abrir.' unless channel_status[:video_configured]

    { browser_action: 'video', message: 'Sala disponível para abrir nesta aba.' }
  end

  def open_module
    name = @args.fetch('route_name')
    raise ArgumentError, 'Módulo desconhecido.' unless JrcCopilot::TaskCatalog::ROUTE_GUIDES.key?(name)

    { route_name: name, navigate: true, message: "Abrir #{JrcCopilot::TaskCatalog::ROUTE_GUIDES[name][:title]}" }
  end

  def open_conversation
    conversation = @access.conversation(@args.fetch('conversation_id'))
    { route_name: 'inbox_dashboard', conversation_id: conversation.display_id, navigate: true,
      message: "Abrir conversa ##{conversation.display_id}" }
  end

  def analyze_conversation_sentiment
    raise Pundit::NotAuthorizedError if @customer_notice || @command&.source_notice_id

    JrcAi::ConversationSentiment.call(@access, @args.fetch('conversation_id'))
  end

  def account_profile
    @account.slice(:id, :name, :locale, :support_email, :reporting_timezone)
  end

  def set_reporting_timezone
    raise ArgumentError, 'Fuso horário inválido.' unless Time.find_zone(@args.fetch('timezone'))

    @account.update!(reporting_timezone: @args.fetch('timezone'))
    { message: "Fuso da agenda e dos relatórios atualizado para #{@account.reporting_timezone}.", route_name: 'general_settings_index' }
  end
end
