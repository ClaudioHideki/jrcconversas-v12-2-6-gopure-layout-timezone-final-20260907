class Api::V1::Accounts::Relationship::RecordsController < Api::V1::Accounts::Relationship::BaseController
  include JrcRelationship::SurveyRecordActions

  def index
    model = JrcRelationship::Workflow::MODELS.fetch(params[:kind])
    scope = relationship_context.records(model).where(assignment_id: filtered_assignments.select(:id))
    scope = survey_scope(model, scope)
    filters = JrcRelationship::RecordFilters.new(model, params, renewal_rules: model == JrcRelationship::Renewal ? renewal_rules : nil)
    scope = filters.identity_scope(scope)
    windows = if model == JrcRelationship::Renewal
                renewal_ranges.keys.index_with { |key| JrcRelationship::RenewalWindow.scope(scope, key, rules: renewal_rules).count }
              end
    scope = filters.operational_scope(filters.renewal_scope(scope))
    render_records(model, scope, windows)
  end

  def render_records(model, scope, windows)
    order = model == JrcRelationship::Action ? { priority: :desc, due_at: :asc, id: :asc } : { updated_at: :desc, id: :desc }
    summary = survey_summary(model, scope)
    records, meta = page(scope.includes(:owner, :assignment).order(order))
    records = records.to_a
    presenter.preload(records.map(&:assignment).uniq(&:id)) if [JrcRelationship::RiskCase, JrcRelationship::Renewal].include?(model)
    render json: { payload: records.map { |row| presenter.record(row) },
                   meta: meta.merge(renewal_windows: windows, renewal_ranges: model == JrcRelationship::Renewal ? renewal_ranges : nil,
                                    survey_report: summary) }
  end

  private :render_records

  def create
    save_record
  end

  def update
    save_record
  end

  def opportunity
    raise ArgumentError, 'Unsupported opportunity origin' unless %w[expansion renewals].include?(params[:kind])

    record = relationship_context.records(JrcRelationship::Workflow::MODELS.fetch(params[:kind])).find(params[:id])
    deal = JrcRelationship::Workflow.new(relationship_context).opportunity!(
      record, pipeline_id: params.require(:pipeline_id), stage_id: params.require(:stage_id), contact_id: params[:contact_id]
    )
    render json: { deal_id: deal.id, route: 'crm_deals' }
  end

  def batch
    ids = params.require(:ids)
    raise ArgumentError, 'Select between 1 and 50 actions' unless ids.is_a?(Array) && ids.size.between?(1, 50)

    attrs = params.require(:record).permit(:status, :due_at, :priority, :result, :owner_id).to_h
    raise Pundit::NotAuthorizedError unless relationship_context.policy.manage?

    rows = relationship_context.records(JrcRelationship::Action).where(id: ids).order(:id)
    raise ActiveRecord::RecordNotFound unless rows.count == ids.uniq.size

    update_actions!(rows, attrs)
    render json: { updated: rows.count }
  end

  private

  def update_actions!(rows, attrs)
    JrcRelationship::Action.transaction do
      rows.each do |row|
        JrcRelationship::Workflow.new(relationship_context).save(kind: 'actions', id: row.id,
                                                                 attributes: attrs.merge('assignment_id' => row.assignment_id,
                                                                                         'lock_version' => row.lock_version))
      end
    end
  end

  def renewal_rules
    assignment = relationship_context.assignment(params[:assignment_id]) if params[:assignment_id].present?
    @renewal_rules ||= relationship_context.configuration(assignment).effective_rules
  end

  def renewal_ranges
    JrcRelationship::RenewalWindow.ranges(rules: renewal_rules)
  end

  def save_record
    attrs = record_attributes
    attrs[:plan] = plan_attributes if params.dig(:record, :plan)
    attrs.merge!(work_item_attributes)
    assign_structured_collections!(attrs)
    result = JrcRelationship::Workflow.new(relationship_context).save(kind: params[:kind], attributes: attrs, id: params[:id])
    render json: presenter.record(result[:record]).merge(survey_token: result[:survey_token]), status: params[:id] ? :ok : :created
  end

  def plan_attributes
    params.require(:record).permit(plan: [:cause, :hypothesis, :strategy, :actions, :concessions, :approval_status])[:plan]
  end

  def work_item_attributes
    params.require(:record).permit(:period_from, :period_to, :notes,
                                   milestones: [:title, :due_at, :status, :owner_id, :evidence, :notes, :activity_id, :task_id,
                                                :ticket_id, :qbr_id])
  end

  def record_attributes
    params.require(:record).permit(
      :assignment_id, :request_id, :lock_version, :owner_id, :reason, :status, :priority, :due_at,
      :result, :kind, :severity, :outcome, :title, :target_on, :project_id, :scheduled_at, :agenda, :summary,
      :proposed_mrr_cents, :renewed_contract_id, :product_id, :contract_id, :source_contract_id, :source_product_id,
      :potential_cents, :evidence, :expansion_kind, :meeting_url, :recording_url, :provider, :contact_id,
      plan: [:cause, :hypothesis, :strategy, :actions, :concessions], goals: [], participants: [], decisions: []
    )
  end

  def assign_structured_collections!(attrs)
    # Structured collections are limited to finite work items, never domain identity copies.
    %w[goals participants decisions].each do |key|
      value = params.dig(:record, key)
      next if value.nil?

      validate_structured_collection!(value)

      attrs[key] = value.map do |row|
        row.permit(:metric, :baseline, :target, :current, :due_at, :status, :title, :name, :email,
                   :owner_id, :evidence, :notes, :activity_id, :task_id, :ticket_id, :qbr_id, :product_id, :user_id, :participant_type,
                   :decision_key).to_h
      end
    end
  end

  def validate_structured_collection!(value)
    return if value.is_a?(Array) && value.length <= 50 && value.all? { |row| row.respond_to?(:permit) }

    raise ArgumentError, 'Use at most 50 structured work items'
  end
end
