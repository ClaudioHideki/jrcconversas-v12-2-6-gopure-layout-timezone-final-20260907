class JrcCrm::ProposalManualLinkService
  def initialize(proposal:, actor:)
    @proposal = proposal
    @actor = actor
  end

  def call
    @proposal.with_lock do
      validate_publication!
      next @proposal if @proposal.public_availability[:available]

      publish_link!
      @proposal
    end
  end

  private

  def validate_publication!
    raise ArgumentError, 'Esta versão não permite liberar um link para aceite.' if @proposal.historical?
    raise ArgumentError, 'Adicione ao menos um produto ou serviço antes de liberar o link.' unless @proposal.proposal_items.exists?

    approvals = @proposal.attributes.values_at('approval_status', 'commercial_approval_status',
                                               'financial_approval_status', 'technical_approval_status')
    unless approvals.all? { |state| %w[approved not_required].include?(state) } &&
           (!JrcCrm::ProposalApprovalRequirements.new(@proposal).required? || @proposal.approval_status == 'approved')
      raise ArgumentError, 'Conclua as aprovações internas antes de copiar o link para envio manual.'
    end

    JrcApprovals::CommercialGate.check!(resource: @proposal, user: @actor, key: 'crm.proposal_send')
  end

  def publish_link!
    anchor = Date.iso8601(@proposal.financial_summary[:first_due_date]) - @proposal.first_billing_days.to_i
    document = JrcCrm::ProposalDocumentArchive.new(@proposal, actor: @actor).capture!
    @proposal.update!(status: 'sent', sent_at: Time.current, last_sent_channel: 'manual_link',
                      last_sent_message_id: nil, last_sent_conversation_id: nil)
    event = @proposal.events.create!(
      account_id: @proposal.account_id, user: @actor, event_type: 'sent',
      description: 'Link liberado para envio manual pelo operador; nenhuma mensagem enviada pelo sistema',
      metadata: { channel: 'manual_link', delivery_method: 'manual_link', financial_anchor_on: anchor.iso8601,
                  provider_delivery_confirmed: false }
    )
    event.document.attach(document)
  end
end
