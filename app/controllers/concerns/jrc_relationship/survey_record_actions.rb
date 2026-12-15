module JrcRelationship::SurveyRecordActions
  def deliver_survey
    survey = relationship_context.records(JrcRelationship::Survey).find(params[:id])
    message = JrcRelationship::SurveyDelivery.new(context: relationship_context, survey: survey, base_url: request.base_url)
                                             .call(conversation_id: params.require(:conversation_id), content: params[:content],
                                                   template_params: survey_template_params)
    render json: { message_id: message.id, conversation_id: message.conversation.display_id }
  end

  def survey_link
    survey = relationship_context.records(JrcRelationship::Survey).find(params[:id])
    raise ArgumentError, 'Survey expired or already answered' if survey.closed_for_response?
    raise ArgumentError, 'Survey is not available for response' if survey.source_type && %w[available sent delivered].exclude?(survey.status)

    render json: { url: "#{request.base_url}/jrc/relacionamento/pesquisas/#{survey.signed_id(purpose: :relationship_survey)}" }
  end

  def export_surveys
    response.headers['Cache-Control'] = 'no-store'
    raise Pundit::NotAuthorizedError unless relationship_context.policy.export?

    signature = relationship_context.access_signature
    csv = JrcRelationship::SurveyReport.new(relationship_context, survey_filters).csv
    audit_survey_export!(signature)
    send_data csv, type: 'text/csv; charset=utf-8', disposition: 'attachment', filename: "survey-responses-#{Date.current.iso8601}.csv"
  end

  def voice_preview
    survey = relationship_context.records(JrcRelationship::Survey).find(params[:id])
    inputs = voice_inputs(survey) if request.post?
    render json: JrcRelationship::SurveyVoicePreview.new(relationship_context, survey).call(inputs: inputs)
  end

  def treat_survey
    raise Pundit::NotAuthorizedError unless relationship_context.policy.manage?

    survey = relationship_context.records(JrcRelationship::Survey).find(params[:id])
    raise ArgumentError, 'Only responses can be treated' unless survey.responded_at

    attrs = treatment_attributes

    survey.with_lock do
      persist_treatment!(survey, attrs)
      relationship_context.audit!(survey, after: attrs.to_h, action: 'survey_treated')
    end
    render json: presenter.record(survey)
  end

  private

  def voice_inputs(survey)
    raise ArgumentError, 'Voice preview requires an explicit dry-run' unless params[:dry_run] == true

    values = params.require(:inputs)
    keys = survey.questions.pluck('key')
    raise ArgumentError, 'Unknown voice input' unless values.respond_to?(:permit) && (values.keys - keys).empty?
    raise ArgumentError, 'Voice input must be scalar' unless values.values.all? { |value| voice_input_scalar?(value) }

    values.permit(*keys).to_h
  end

  def voice_input_scalar?(value)
    value.nil? || value.is_a?(String) || value.is_a?(Numeric)
  end

  def audit_survey_export!(signature)
    fresh = JrcRelationship::Context.new(relationship_context.member)
    raise Pundit::NotAuthorizedError unless fresh.policy.export? && fresh.access_signature == signature

    fresh.audit!(Current.account, action: 'survey_report_exported',
                                  after: { scope: 'authorized_survey_responses', filters: survey_filters, format: 'csv' })
  end

  def survey_template_params
    value = params[:template_params]
    return if value.nil?

    raise ArgumentError, 'Invalid template parameters' unless value.respond_to?(:to_unsafe_h)

    value.to_unsafe_h
  end

  def treatment_attributes
    attrs = params.require(:record).permit(:treatment_status, :treatment_cause)
    raise ArgumentError, 'Record the treatment cause' if attrs[:treatment_status] == 'treated' && attrs[:treatment_cause].blank?

    attrs
  end

  def persist_treatment!(survey, attrs)
    survey.update!(attrs.merge(treated_at: attrs[:treatment_status] == 'treated' ? Time.current : nil))
  end

  def survey_summary(model, _scope)
    return unless model == JrcRelationship::Survey

    report = JrcRelationship::SurveyReport.new(relationship_context, survey_filters)
    JrcRelationship::SurveySummary.new(
      relationship_context, report.scope(action: 'report'),
      selected_period: params[:from].present?, cohort: report.cohort_scope,
      cohort_available: report.cohort_available?, cohort_period: report.cohort_period
    ).call
  end

  def survey_scope(model, scope)
    return scope unless model == JrcRelationship::Survey

    JrcRelationship::SurveyReport.new(relationship_context, survey_filters).scope
  end

  def survey_filters
    params.permit(:assignment_id, :company_id, :contact_id, :owner_id, :agent_id, :team_id, :business_unit_id, :unit_id,
                  :contract_id, :product_id, :type, :classification, :treatment_status, :source_type, :record_status,
                  :definition_id, :rule_id, :record_id,
                  :portfolio_owner_id, :portfolio_status, :segment_id, :complexity, :mode,
                  :from, :to, :period_basis, :score_min, :score_max, :channel, :q)
  end
end
