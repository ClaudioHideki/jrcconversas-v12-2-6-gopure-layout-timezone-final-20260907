module JrcNico::SalesTools
  def list_activities
    scope = @access.crm_scope(JrcCrm::Activity, owner: :user_id)
    if @customer_conversation
      leads = @access.crm_scope(JrcCrm::Lead).where(contact_id: @customer_conversation.contact_id).select(:id)
      deals = @access.crm_scope(JrcCrm::Deal).where(contact_id: @customer_conversation.contact_id).select(:id)
      scope = scope.where(lead_id: leads).or(scope.where(deal_id: deals))
    end
    scope = scope.where(@args.slice('lead_id', 'deal_id'))
    scope.order(due_at: :asc).limit(30).map { |r| r.slice(:id, :title, :due_at, :status, :lead_id, :deal_id) }
  end

  def create_activity
    lead = @access.crm_scope(JrcCrm::Lead).find(@args['lead_id']) if @args['lead_id']
    deal = @access.crm_scope(JrcCrm::Deal).find(@args['deal_id']) if @args['deal_id']
    due_at = parse_time(@args.fetch('due_at'))
    validate_meeting!(due_at) if @args['activity_type'] == 'meeting'

    activity = @account.jrc_crm_activities.new(@args.slice('title', 'activity_type', 'description').merge(
                                                 user: @user, lead: lead, deal: deal, due_at: due_at
                                               ))
    result = JrcCrm::ActivityDispatchService.new(activity: activity, actor: @user).call
    raise ArgumentError, result[:error].to_s unless result[:success]

    record_result(activity, 'Atividade agendada; nenhum convite externo foi enviado', 'crm_activities')
  end

  def update_activity
    activity = @access.crm_scope(JrcCrm::Activity, owner: :user_id).find(@args.fetch('activity_id'))
    attrs = @args.except('activity_id', 'due_at')
    attrs['due_at'] = parse_time(@args['due_at']) if @args['due_at']
    attrs['completed_at'] = @args['status'] == 'completed' ? Time.current : nil if @args['status']
    activity.update!(attrs)
    record_result(activity, 'Atividade atualizada', 'crm_activities')
  end

  def list_products
    search(@account.jrc_crm_products.where(active: true), 'name').map do |product|
      product.slice(:id, :name, :description, :active, :unit_price_cents, :currency, :billing_model, :minimum_quantity,
                    :setup_fee_cents, :scope_included, :scope_excluded, :sales_unit)
    end
  end

  def create_proposal
    deal = @access.crm_scope(JrcCrm::Deal).find(@args.fetch('deal_id'))
    proposal = JrcCrm::ProposalBuilderService.new(deal: deal, actor: @user).call
    record_result(proposal, 'Proposta preparada para revisão e aprovação no CRM', 'crm_proposals').tap do |result|
      result[:record]['items'] = proposal.proposal_items.map do |item|
        item.attributes.slice('id', 'product_id', 'name_snapshot', 'quantity', 'unit_price_cents')
      end
    end
  end

  def list_proposals
    scope = @access.crm_scope(JrcCrm::Proposal)
    if @customer_conversation
      scope = scope.where(deal_id: @access.crm_scope(JrcCrm::Deal).where(contact_id: @customer_conversation.contact_id).select(:id))
    end
    scope = scope.where(deal_id: @access.crm_scope(JrcCrm::Deal).find(@args['deal_id']).id) if @args['deal_id']
    search(scope, 'title').map { |r| r.slice(:id, :title, :deal_id, :status, :total_cents, :valid_until) }
  end

  def read_proposal
    proposal = @access.crm_scope(JrcCrm::Proposal).find(@args.fetch('proposal_id'))
    record_result(proposal, 'Proposta consultada', 'crm_proposals').merge(
      details: proposal.slice(:title, :solution_description, :status, :approval_status, :total_cents, :monthly_cents,
                              :implementation_cents, :valid_until, :term_months),
      items: proposal.proposal_items.map do |item|
        item.slice(:id, :product_id, :name_snapshot, :quantity, :unit_price_cents, :billing_model, :total_cents)
      end
    )
  end

  private

  def validate_meeting!(due_at)
    raise ArgumentError, 'Informe uma data e horário futuros para a reunião.' if due_at <= Time.current
    return unless @account.jrc_crm_activities.exists?(user: @user, activity_type: 'meeting', status: 'scheduled', due_at: due_at)

    raise ArgumentError, 'Já existe uma reunião do operador neste horário. Confirme outro horário antes de agendar.'
  end
end
