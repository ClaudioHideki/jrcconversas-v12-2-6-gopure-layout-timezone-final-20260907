module JrcNico::CrmTools
  def list_leads
    scope = @access.crm_scope(JrcCrm::Lead)
    scope = scope.where(contact_id: @customer_conversation.contact_id) if @customer_conversation
    scope = scope.where(contact_id: @access.contact(@args['contact_id']).id) if @args['contact_id']
    search(scope, 'name').map { |r| r.slice(:id, :name, :status, :contact_id, :notes) }
  end

  def create_lead
    lead = @args['conversation_id'] ? lead_from_conversation : lead_from_contact
    record_result(lead, 'Lead criado ou reutilizado', 'crm_leads')
  end

  private

  def lead_from_conversation
    conversation = @access.conversation(@args['conversation_id'])
    result = JrcCrm::ConversationLeadService.new(account: @account, actor: @user, conversation: conversation).call
    lead = result.fetch(:lead)
    @access.crm_scope(JrcCrm::Lead).find(lead.id)
    attrs = @args.slice('name', 'company_name', 'email', 'phone', 'notes')
    lead.update!(attrs) if result.fetch(:created) && attrs.any?
    lead
  end

  def lead_from_contact
    contact = @access.contact(@args['contact_id']) if @args['contact_id']
    attrs = @args.slice('name', 'company_name', 'email', 'phone', 'notes')
    attrs['name'] ||= contact&.name
    attrs['email'] ||= contact&.email
    attrs['phone'] ||= contact&.phone_number
    existing_lead(contact) || @account.jrc_crm_leads.create!(attrs.merge(contact: contact, owner: @user, source: 'nico'))
  end

  def existing_lead(contact)
    return unless contact

    existing = @access.crm_scope(JrcCrm::Lead).where(contact_id: contact.id).limit(21).to_a
    raise ArgumentError, "Há vários leads para este contato. Selecione o ID: #{existing.map(&:id).join(', ')}." if existing.size > 1

    existing.first
  end

  public

  def update_lead
    lead = @access.crm_scope(JrcCrm::Lead).find(@args.fetch('lead_id'))
    raise ArgumentError, 'Use a conversão para converter um lead.' if @args['status'] && %w[new in_contact qualified
                                                                                            unqualified].exclude?(@args['status'])

    lead.update!(@args.except('lead_id'))
    record_result(lead, 'Lead atualizado', 'crm_leads')
  end

  def convert_lead
    lead = @access.crm_scope(JrcCrm::Lead).find(@args.fetch('lead_id'))
    result = JrcCrm::LeadConversionService.new(lead: lead, account: @account, actor: @user, params: @args.except('lead_id').symbolize_keys).call
    raise ArgumentError, result[:error].to_s unless result[:success]

    record_result(result[:deal], 'Lead convertido em negócio', 'crm_deals')
  end

  def list_deals
    scope = @access.crm_scope(JrcCrm::Deal)
    scope = scope.where(contact_id: @customer_conversation.contact_id) if @customer_conversation
    search(scope, 'title').map { |r| r.slice(:id, :title, :status, :stage_id, :pipeline_id, :value_cents, :contact_id) }
  end

  def list_pipelines
    @account.jrc_crm_pipelines.limit(20).map { |p| p.slice(:id, :name).merge(stages: p.stages.map { |s| s.slice(:id, :name, :is_won, :is_lost) }) }
  end

  def move_deal
    deal = @access.crm_scope(JrcCrm::Deal).find(@args.fetch('deal_id'))
    stage = @account.jrc_crm_stages.find(@args.fetch('stage_id'))
    if stage.is_lost?
      deal.lost_reason = @account.jrc_crm_lost_reasons.find(@args.fetch('lost_reason_id'))
      deal.lost_reason_note = @args['lost_reason_note']
    end
    result = JrcCrm::DealPipelineService.new(deal: deal, stage: stage, actor: @user).call
    raise ArgumentError, result[:error].to_s unless result[:success]

    record_result(result[:deal], 'Etapa atualizada', 'crm_deals')
  end
end
