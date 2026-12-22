class JrcNico::ToolExecutor
  include JrcNico::ConversationTools
  include JrcNico::CrmTools
  include JrcNico::SalesTools
  include JrcNico::ChannelTools

  def initialize(access, customer_notice: nil, command: nil)
    @access = access.authorize!
    @account = access.account
    @user = access.user
    @customer_conversation = customer_notice && @access.conversation(customer_notice.conversation.display_id)
    @customer_notice = customer_notice
    @command = command
  end

  def call(name, arguments)
    validate_request!(name, arguments)

    return JrcNico::DomainActions.new(@access, command: @command).call(name, arguments) if JrcNico::DomainToolCatalog::TOOLS.key?(name)
    return JrcNico::HelpdeskToolActions.new(@access, command: @command).call(name, arguments) if JrcNico::HelpdeskToolCatalog::TOOLS.key?(name)
    return JrcNico::AutomationActions.new(@access).call(name, arguments) if JrcNico::AutomationActions::TOOLS.key?(name)
    return JrcNico::CommercialActions.new(@access).call(name, arguments) if JrcNico::CommercialActions::TOOLS.include?(name)
    return JrcNico::ModuleActions.new(@access).prepare(name, arguments) if JrcNico::ModuleActions::TOOLS.key?(name)

    @args = arguments
    # Dispatch is bounded by ToolCatalog, never by a model-supplied Ruby method.
    public_send(name)
  end

  def validate_request!(name, arguments)
    JrcNico::Helpdesk::ExecutionGuard.authorize!(@access, @command)
    JrcNico::ToolCatalog.new(@access).validate!(name, arguments)
    raise Pundit::NotAuthorizedError if internal_tool?(name) && (@customer_notice || @command&.source_notice_id)
  end

  def internal_tool?(name)
    JrcNico::DomainToolCatalog::TOOLS.key?(name) || JrcNico::HelpdeskToolCatalog::TOOLS.key?(name) ||
      JrcNico::ModuleActions::PROJECT_TASK_TOOLS.include?(name)
  end

  def search_contacts
    query = "%#{ActiveRecord::Base.sanitize_sql_like(@args.fetch('query'))}%"
    scope = @account.contacts
    scope = scope.where(id: @customer_conversation.contact_id) if @customer_conversation
    scope.where('name ILIKE :q OR email ILIKE :q OR phone_number ILIKE :q', q: query).limit(20)
         .select { |c| @access.policy(c).show? }.map { |c| contact_snapshot(c) }
  end

  def list_contacts
    scope = @account.contacts
    scope = scope.where(id: @customer_conversation.contact_id) if @customer_conversation
    scope.order(id: :desc).limit(20)
         .select { |c| @access.policy(c).show? }.map { |c| contact_snapshot(c) }
  end

  def count_contacts
    scope = @account.contacts
    scope = scope.where(id: @customer_conversation.contact_id) if @customer_conversation
    { count: scope.find_each.count { |c| @access.policy(c).show? } }
  end

  def create_contact
    raise Pundit::NotAuthorizedError unless @access.policy(Contact).create?

    attrs = contact_attributes
    raise ArgumentError, 'Informe telefone com DDI/DDD ou email.' if attrs['phone_number'].blank? && attrs['email'].blank?

    # Account lock serializes duplicate checks from NICO commands.
    duplicates = @account.contacts.where(phone_number: attrs['phone_number']).where.not(phone_number: [nil, ''])
    duplicates = duplicates.or(@account.contacts.where(email: attrs['email']).where.not(email: [nil, '']))
    raise ArgumentError, 'Já existe um contato com esse telefone ou email. Busque e selecione o cadastro existente.' if duplicates.exists?

    record_result(@account.contacts.create!(attrs), 'Contato criado', 'contacts_dashboard_index')
  end

  def update_contact
    contact = @access.contact(@args.fetch('contact_id'), :update?)
    contact.update!(contact_attributes)
    record_result(contact, 'Contato atualizado', 'contacts_dashboard_index')
  end

  def list_team
    { users: @account.users.limit(100).map { |u| u.slice(:id, :name) }, teams: @account.teams.limit(100).map { |t| t.slice(:id, :name) } }
  end

  def search_knowledge
    JrcNico::KnowledgeDocument.where(account: @account).matching(@args.fetch('query'))
                              .limit(5).map { |d| { id: d.id, resource_type: d.class.name, title: d.title, body: d.excerpt(4000) } }
  end

  def delegate_conversations
    delegations = JrcNico::DelegationService.new(@access).start(@args)
    { message: "Atendimento temporário delegado em #{delegations.size} conversa(s). Nenhuma regra recorrente foi criada.",
      operation_kind: 'temporary_delegation', conversations: delegations }
  end

  def take_over
    @args.fetch('conversation_ids').map do |id|
      conversation = @access.conversation(id)
      JrcNico::DelegationService.stop(conversation, reason: 'human_takeover', user: @user)
      conversation_snapshot(conversation).merge(message: 'Atendimento devolvido ao operador')
    end
  end

  private

  def contact_attributes
    @args.slice('name', 'email', 'phone_number').tap do |attrs|
      attrs['email'] = attrs['email'].strip.downcase if attrs['email']
      attrs['phone_number'] = attrs['phone_number'].gsub(/[\s().-]/, '') if attrs['phone_number']
    end
  end

  def search(scope, column)
    scope = scope.where("#{column} ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(@args['query'])}%") if @args['query'].present?
    scope.order(updated_at: :desc).limit(20)
  end

  def record_result(record, message, route)
    JrcNico::ToolResultProjection.new(@access, account: @account).record_result(record, message, route)
  end

  def contact_snapshot(contact)
    JrcNico::ToolResultProjection.new(@access, account: @account).contact_snapshot(contact)
  end

  def conversation_snapshot(conversation)
    JrcNico::ToolResultProjection.new(@access, account: @account).conversation_snapshot(conversation)
  end

  def parse_time(value)
    zone = Time.find_zone(@account.reporting_timezone) || Time.zone
    zone.parse(value).tap { |time| raise ArgumentError, 'Data/hora inválida.' unless time }
  end
end
