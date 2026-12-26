require 'csv'

class Api::V1::Accounts::JrcCampaigns::CampaignsController < Api::V1::Accounts::JrcCampaigns::BaseController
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
    @campaign.request_review!
    render json: serialize(@campaign).merge(review_snapshot: @campaign.review_snapshot)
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
    return render_not_editable unless @campaign.editable?

    if @campaign.update(campaign_params)
      reschedule_pending_launch if @campaign.scheduled? && @campaign.saved_change_to_scheduled_at?
      render json: serialize(@campaign.reload)
    else
      render json: { errors: @campaign.errors.full_messages }, status: :unprocessable_entity
    end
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

  def pause
    @campaign.pause!
    render json: serialize(@campaign)
  end

  def resume
    @campaign.resume!
    render json: serialize(@campaign)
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

  def export
    @progress = @campaign.executions.to_h { |execution| [execution.id, JrcCampaigns::Progress.for(execution)[:progress]] }
    report_scope = @campaign.recipients.includes(:inbox, :execution)
                            .select("jrc_campaign_recipients.*, NOT #{JrcCampaigns::Progress::PENDING} AS processed")
    csv = CSV.generate(headers: true) do |output|
      output << ['Nome', 'Canal', 'Destino', 'Telefone', 'E-mail', 'Caixa', 'Execução', 'Status', 'Agendado em', 'Enviado em', 'Entregue em',
                 'Lido em', 'Respondido em', 'Erro', 'Processado', 'Recuperado', 'Código do provedor', 'Progresso da execução (%)']
      report_scope.find_each do |recipient|
        output << export_row(recipient)
      end
    end
    send_data csv, filename: "jrc-campanha-#{@campaign.id}-relatorio.csv", type: 'text/csv; charset=utf-8'
  end

  private

  def export_row(recipient)
    zone = @campaign.sending_window['timezone'].presence || 'UTC'
    dates = %i[scheduled_at sent_at delivered_at read_at replied_at].map { |key| recipient.public_send(key)&.in_time_zone(zone)&.iso8601 }
    [recipient.name, @campaign.delivery_channel, recipient.destination, recipient.phone_number, recipient.email,
     recipient.inbox&.name, recipient.execution&.run_number, recipient.status, *dates, recipient.error_message,
     recipient.processed,
     recipient.metadata.key?('dispatch_recovery'), recipient.metadata['meta_error_code'], @progress[recipient.execution_id]]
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

  def reschedule_pending_launch
    return unless @campaign.scheduled_at&.future?

    @campaign.request_launch_job!
  end

  def render_not_editable
    render json: {
      errors: ['A campanha precisa estar em rascunho ou agendada para ser editada. Pause/cancele a execução antes de alterações estruturais.']
    }, status: :unprocessable_entity
  end
end
