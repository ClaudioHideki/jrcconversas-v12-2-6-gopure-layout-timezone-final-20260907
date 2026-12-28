module JrcCampaigns::DiagnosticEndpoint
  def diagnostic
    campaign = params[:campaign_id].present? ? scope.find(params[:campaign_id]) : diagnostic_draft
    render json: JrcCampaigns::Diagnostic.new(campaign).call
  rescue ArgumentError, KeyError
    render json: { errors: ['Confira o público, a caixa e os campos da mensagem.'] }, status: :unprocessable_entity
  end
end
