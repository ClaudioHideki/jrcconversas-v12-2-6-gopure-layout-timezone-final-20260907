require 'csv'

class Api::V1::Accounts::JrcCampaigns::CampaignsController < Api::V1::Accounts::JrcCampaigns::BaseController
  include JrcCampaigns::CampaignExport
  include JrcCampaigns::AudiencePresentation

  include JrcCampaigns::CampaignParameters

  rescue_from JrcCustomers::CampaignFilter::InvalidFilter do |exception|
    render json: { error: exception.message }, status: :unprocessable_entity
  end

  before_action :set_campaign,
                only: [:show, :update, :destroy, :operations, :launch, :pause, :resume, :cancel, :duplicate, :report, :export, :preview,
                       :request_review, :approve]

  before_action only: [:update, :duplicate, :destroy] do
    render json: { errors: ['Gerencie esta etapa em Sequências.'] }, status: :unprocessable_entity if @campaign.sequence_stage?
  end

  def request_review
    change = JrcCampaigns::AudienceReview.new(@campaign).open(params[:audience_token])
    if change
      return render json: { audience_change: change, errors: [JrcCampaigns::AudienceConfirmation::MESSAGE] },
                    status: :unprocessable_entity
    end

    render json: serialize(@campaign).merge(review_snapshot: @campaign.review_snapshot, insights: JrcCampaigns::AudienceInsights.new(@campaign).call)
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def approve
    @campaign.approve!(Current.user, params[:digest])
    render json: serialize(@campaign)
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def index
    # Unreviewed drafts for large calendars are paged in Sequences. Loading all
    # 40,000 stages here would block the dashboard before that tab can open.
    visible = scope.where.not("status = 'draft' AND review_digest IS NULL AND metadata @> ?", { large_calendar: true }.to_json)
    campaigns = visible.includes(:steps, :executions, campaign_inboxes: :inbox).order(created_at: :desc)
    render json: campaigns.map { |campaign| serialize(campaign) }
  end

  def analytics
    render json: JrcCampaigns::DashboardService.new(
      Current.account,
      period: params[:period],
      campaign_id: params[:campaign_id],
      delivery_channel: params[:delivery_channel]
    ).as_json
  end

  def diagnostic
    campaign = params[:campaign_id].present? ? scope.find(params[:campaign_id]) : diagnostic_draft
    render json: JrcCampaigns::Diagnostic.new(campaign).call
  rescue ArgumentError, KeyError
    render json: { errors: ['Confira o público, a caixa e os campos da mensagem.'] }, status: :unprocessable_entity
  end

  def audience_preview
    campaign = scope.new(audience_preview_params)
    render json: audience_preview_json(campaign, recipient_preview_params)
  end

  def validate_message
    inbox = Current.account.inboxes.find(test_message_params.fetch(:inbox_id))
    values = test_message_params.fetch(:step).to_h
    JrcCampaigns::TemplateConfiguration.new(inbox: inbox, step: values).payload if values['kind'] == 'template'
    render json: { valid: true, sent: false }
  rescue ArgumentError, KeyError, ActiveRecord::RecordNotFound => e
    render json: { valid: false, sent: false, errors: [e.message] }, status: :unprocessable_entity
  end

  def test_message
    result = JrcCampaigns::TestMessageService.new(
      account: Current.account,
      user: Current.user,
      delivery_channel: test_message_params[:delivery_channel],
      phone_number: test_message_params[:phone_number],
      email: test_message_params[:email],
      inbox_id: test_message_params[:inbox_id],
      step: test_message_params[:step],
      idempotency_key: test_message_params[:idempotency_key],
      operator_confirmed: test_message_params[:operator_confirmed]
    ).perform
    render json: result
  rescue StandardError => e
    render json: { errors: [e.message] }, status: :unprocessable_entity
  end

  def show
    render json: serialize(@campaign)
  end

  def create
    campaign = scope.new(campaign_params)
    campaign.created_by = Current.user
    if campaign.save
      render json: serialize(campaign), status: :created
    else
      render json: { errors: campaign.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def update
    @campaign.with_lock do
      next render_not_editable unless @campaign.editable?

      scheduled = @campaign.scheduled? || @campaign.paused_schedule?
      @campaign.assign_attributes(campaign_params)
      if scheduled
        unless @campaign.trigger_type == 'scheduled'
          next render json: { errors: ['Escolha um novo agendamento futuro.'] }, status: :unprocessable_entity
        end

        @campaign.validate_launch_time!
        @campaign.assign_attributes(status: 'draft', paused_at: nil, approved_digest: nil, approved_at: nil,
                                    approved_by: nil, approval_expires_at: nil, review_digest: nil, review_snapshot: {})
      end
      @campaign.save!
      render json: serialize(@campaign.reload)
    end
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def destroy
    @campaign.with_lock do
      next render_not_editable if @campaign.running? || @campaign.paused?

      @campaign.destroy!
      head :no_content
    end
  end

  def operations
    result = JrcCampaigns::Operations.new(@campaign, Current.user).perform(params[:operation], params[:confirmation])
    render json: result
  rescue ActiveRecord::RecordInvalid, JrcCampaigns::ScheduleGuard::Closed, ArgumentError => e
    render json: { errors: [JrcCampaigns::LaunchFailure.message(e)] }, status: :unprocessable_entity
  end

  def launch
    @campaign.launch!
    render json: serialize(@campaign.reload)
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages.presence || ['Selecione uma caixa de envio e adicione ao menos uma mensagem.'] },
           status: :unprocessable_entity
  end

  def export
    export_campaign_csv
  end

  def pause
    @campaign.pause!
    render json: serialize(@campaign)
  end

  def resume
    @campaign.resume!
    render json: serialize(@campaign)
  rescue ActiveRecord::RecordInvalid => e
    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def cancel
    @campaign.cancel!
    render json: serialize(@campaign)
  end

  def duplicate
    copy = nil
    JrcCampaigns::Campaign.transaction do
      copy = scope.create!(duplicate_attributes)
      @campaign.campaign_inboxes.each do |link|
        copy.campaign_inboxes.create!(inbox: link.inbox, position: link.position, weight: link.weight, enabled: link.enabled)
      end
      @campaign.steps.each do |step|
        copy.steps.create!(step.attributes.except('id', 'campaign_id', 'created_at', 'updated_at'))
      end
    end
    render json: serialize(copy), status: :created
  end

  def preview
    render json: audience_preview_json(@campaign)
  end

  def report
    render json: JrcCampaigns::ReportService.new(@campaign, page: params[:page], per_page: params[:per_page]).as_json
  end

  private

  def diagnostic_draft
    attrs = campaign_params.to_h
    %w[steps_attributes campaign_inboxes_attributes].each do |key|
      attrs[key] = Array(attrs[key]).reject { |item| item['_destroy'] }.map { |item| item.except('id') }
    end
    campaign = scope.new(attrs.except('inbox_id'))
    campaign.campaign_inboxes.each { |link| link.inbox = Current.account.inboxes.find(link.inbox_id) }
    campaign
  end

  def scope
    Current.account.jrc_campaigns
  end

  def set_campaign
    @campaign = scope.find(params[:id])
  end

  def serialize(campaign)
    JrcCampaigns::CampaignSerializer.new(campaign).as_json
  end

  def render_not_editable
    render json: {
      errors: ['A campanha precisa estar em rascunho ou agendada para ser editada. Pause/cancele a execução antes de alterações estruturais.']
    }, status: :unprocessable_entity
  end
end
