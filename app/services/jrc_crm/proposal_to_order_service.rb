module JrcCrm
  class ProposalToOrderService
    attr_reader :created

    def initialize(proposal:, actor:)
      @proposal = proposal
      @actor = actor
      @created = false
    end

    def call
      @created = false
      # Serialize conversions across the whole revision family, not just one
      # version. Accepted order snapshots remain immutable.
      history = JrcCrm::ProposalVersionHistory.new(@proposal)
      history.root.with_lock do
        @proposal.reload
        version_ids = history.ids
        latest = @proposal.account.jrc_crm_proposals.where(id: version_ids).order(version_number: :desc, id: :desc).first!
        raise CommercialFinancials::InvalidTerms, 'Utilize a versão atual da proposta para consultar ou gerar o pedido.' if latest.id != @proposal.id
        raise CommercialFinancials::InvalidTerms, 'A proposta precisa estar aceita' unless @proposal.accepted?
        raise CommercialFinancials::InvalidTerms, 'A proposta precisa ter um cliente vinculado' unless @proposal.customer_contact
        unless @proposal.sent_at && @proposal.accepted_at
          raise CommercialFinancials::InvalidTerms, 'O aceite exige envio e registro da data do aceite.'
        end
        if @proposal.public_token_revoked_at || (@proposal.public_token_expires_at && @proposal.public_token_expires_at <= Time.current) ||
           (@proposal.valid_until && @proposal.valid_until < Date.current)
          raise CommercialFinancials::InvalidTerms, 'Proposta expirada ou revogada não pode gerar pedido.'
        end

        JrcApprovals::CommercialGate.check!(resource: @proposal, user: @actor, key: 'crm.proposal_convert')
        existing = existing_order_for(version_ids)
        next reuse_order(existing) if existing

        if @proposal.account.jrc_crm_audit_events.where(event_type: 'order_deletion_executed', to_value: 'deleted')
                    .where("metadata ->> 'proposal_id' IN (?)", version_ids.map(&:to_s)).exists?
          raise CommercialFinancials::InvalidTerms,
                'O pedido desta proposta foi excluído administrativamente. Revise o histórico antes de continuar.'
        end

        terms = @proposal.financial_summary
        snapshot = JrcCrm::ProposalSerializer.new(@proposal).as_json.merge(
          'company_name' => business_unit&.name.presence || @proposal.issuer_company_name.presence || @proposal.account.name,
          'document_brand' => DocumentBranding.name(@proposal.account), 'origin' => 'proposal',
          'proposal_number' => @proposal.proposal_number, 'company_id' => @proposal.customer_company&.id,
          'customer_name' => @proposal.customer_company&.name || @proposal.customer_contact&.name,
          'proposal_version' => @proposal.version_number,
          'accepted_at' => @proposal.accepted_at,
          'first_due_date' => terms[:first_due_date],
          'relationship_origin' => @proposal.relationship_origin,
          'source_contract_id' => @proposal.relationship_origin['source_contract_id']
        )
        order = JrcCrm::SalesOrder.create!(
          OrderFinancials.attributes_for(terms).merge(
            account: @proposal.account, deal: @proposal.deal, proposal: @proposal,
            contact: @proposal.customer_contact, owner: @proposal.owner || @actor, created_by: @actor,
            business_unit: business_unit, source_type: 'proposal', order_origin: order_origin,
            proposal_version: @proposal.version_number, sold_at: Time.current,
            snapshot: OrderFinancials.snapshot_for(terms, snapshot)
          )
        )
        terms[:items].each { |item| order.order_items.create!(item) }
        audit_created!(order)
        @created = true
        order
      end
    end

    private

    def existing_order_for(version_ids)
      orders = @proposal.account.jrc_crm_sales_orders.where(proposal_id: version_ids)
      active = orders.where.not(status: 'canceled').order(:id).limit(2).to_a
      if active.size > 1
        raise CommercialFinancials::InvalidTerms, 'Esta proposta já possui mais de um pedido no histórico. Revise os vínculos existentes.'
      end

      if active.empty? && version_ids.size > 1 && orders.exists?
        raise CommercialFinancials::InvalidTerms, 'O pedido desta proposta está cancelado. Revise o pedido existente antes de continuar.'
      end

      active.first
    end

    def reuse_order(order)
      if order.contact_id != @proposal.customer_contact.id || order.deal_id != @proposal.deal_id
        raise CommercialFinancials::InvalidTerms, 'O pedido existente pertence ao cliente ou negócio anterior. Revise o vínculo comercial.'
      end

      if order.proposal_id != @proposal.id
        @proposal.events.find_or_create_by!(event_type: 'order_reused') do |event|
          event.account_id = @proposal.account_id
          event.user = @actor
          event.description = 'Revisão vinculada ao pedido existente, sem gerar outro pedido'
          event.metadata = { sales_order_id: order.id, source_proposal_id: order.proposal_id }
        end
      end
      order
    end

    def order_origin
      return 'renewal' if @proposal.relationship_origin['source_contract_id'].present?
      return 'expansion' if @proposal.relationship_origin['relationship_resource_type'] == 'JrcRelationship::ExpansionSignal'

      'proposal_deal'
    end

    def audit_created!(order)
      JrcCrm::AuditEvent.create!(
        account_id: order.account_id, actor_type: 'User', actor_id: @actor&.id,
        event_type: 'order_created', resource_type: 'JrcCrm::SalesOrder', resource_id: order.id,
        from_value: {}, to_value: {}, metadata: {
          source: 'accepted_proposal', order_origin: order.order_origin, contact_id: order.contact_id,
          deal_id: order.deal_id, proposal_id: order.proposal_id, proposal_version: order.proposal_version,
          created_at: order.created_at&.iso8601
        }
      )
    rescue StandardError => e
      Rails.logger.warn("JRC CRM proposal-to-order audit failed: #{e.message}")
    end

    def business_unit
      @business_unit ||= JrcCrm::BusinessUnit.find_by(id: @proposal.business_unit_id, account_id: @proposal.account_id)
    end
  end
end
