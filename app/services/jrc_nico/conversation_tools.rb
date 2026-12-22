module JrcNico::ConversationTools
  def list_conversations
    conversations = visible_conversations
    matches = conversations.select do |c|
      (@args['status'].blank? || c.status == @args['status']) &&
        (@args['query'].blank? || c.contact.name.to_s.downcase.include?(@args['query'].downcase))
    end
    matches.first(20).map { |c| conversation_snapshot(c) }
  end

  def conversation_opportunity_batch
    conversations = visible_conversations
    conversations = conversations.select { |record| record.status == @args['status'] } if @args['status'].present?
    page = @args.fetch('page', 1)
    batch = conversations.slice((page - 1) * 10, 10) || []
    { scope: 'Amostra das 200 conversas recentes da conta, filtrada pelas permissões do operador; não representa todo o histórico.',
      visible_in_sample: conversations.size, page: page, next_page: page * 10 < conversations.size ? page + 1 : nil,
      statuses: @args['status'].presence || 'all', message_limit: 5,
      conversations: batch.map { |conversation| opportunity_snapshot(conversation) } }
  end

  def conversation_sample_messages(conversation)
    conversation.messages.where(private: false, message_type: [:incoming, :outgoing]).reorder(id: :desc).limit(5).reverse.map do |message|
      { id: message.id, message_type: message.message_type, content: message.content.to_s.first(300), created_at: message.created_at }
    end
  end

  def read_conversation
    conversation = @access.conversation(@args.fetch('conversation_id'))
    conversation_snapshot(conversation).merge(messages: conversation.messages.where(private: false).reorder(id: :desc).limit(30).reverse.map do |m|
      m.slice(:id, :message_type, :content, :status, :created_at)
    end)
  end

  def send_message
    conversation = @access.conversation(@args.fetch('conversation_id'))
    message = conversation.with_lock do
      validate_public_send!(conversation) unless @args['private'] == true

      Messages::MessageBuilder.new(@user, conversation, @args.slice('content', 'private').symbolize_keys).perform
    end
    { message: @args['private'] ? 'Nota interna registrada' : 'Mensagem registrada para envio pelo canal',
      id: message.id, status: message.status, conversation_id: conversation.display_id, route_name: 'home' }
  end

  def update_conversation
    conversation = @access.conversation(@args.fetch('conversation_id'))
    conversation.with_lock do
      if @args.keys.intersect?(%w[status assignee_id team_id]) && bot_handling?(conversation)
        raise ArgumentError, 'Esta conversa pertence a um bot ou Flow. Faça a transferência para humano no fluxo responsável.'
      end

      JrcNico::DelegationService.stop(conversation, reason: 'operator_action')
      conversation.reload
      assign_operator(conversation) if @args['assignee_id']
      apply_changes(conversation)
    end
    conversation_snapshot(conversation).merge(message: 'Conversa atualizada')
  end

  private

  def visible_conversations
    @customer_conversation ? [@customer_conversation] : @access.conversations
  end

  def opportunity_snapshot(conversation)
    leads = @access.crm? ? @access.crm_scope(JrcCrm::Lead).where(contact_id: conversation.contact_id).limit(20).pluck(:id) : []
    conversation_snapshot(conversation).merge(lead_ids: leads, messages: conversation_sample_messages(conversation))
  end

  def bot_handling?(conversation)
    conversation.assignee_agent_bot_id.present? || JrcFlows::Access.inbox_bot_owned?(conversation) ||
      JrcFlowRun.live.exists?(account_id: @account.id, conversation_id: conversation.id)
  end

  def validate_public_send!(conversation)
    if JrcNico::BrokerSendBinding.resolve(account_id: @account.id, inbox_id: conversation.inbox_id)
      raise ArgumentError, 'Esta caixa possui um vínculo Flow/Broker. Prepare uma nova prévia de envio coordenado.'
    end
    return unless bot_handling?(conversation)

    raise ArgumentError, 'Esta conversa está sob atendimento de um bot ou Flow. Use a transferência para humano antes de enviar pelo NICO.'
  end

  def assign_operator(conversation)
    assignee = @account.users.find(@args['assignee_id'])
    unless @access.membership.administrator? || conversation.inbox.members.exists?(id: assignee.id)
      raise ArgumentError,
            'Responsável sem acesso à caixa.'
    end

    Conversations::AssignmentService.new(conversation: conversation, assignee_id: assignee.id).perform
  end

  def apply_changes(conversation)
    conversation.team = @account.teams.find(@args['team_id']) if @args['team_id']
    conversation.label_list = @args['labels'] if @args.key?('labels')
    if @args['status']
      raise ArgumentError, 'Status inválido.' unless Conversation.statuses.key?(@args['status'])

      conversation.status = @args['status']
    end
    conversation.priority = @args['priority'] if @args['priority']
    conversation.snoozed_until = parse_time(@args['snoozed_until']) if @args['snoozed_until']
    conversation.save!
  end
end
