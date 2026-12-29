class JrcCampaigns::ReportService
  def initialize(campaign, page: 1, per_page: 50)
    @campaign = campaign
    @page = [page.to_i, 1].max
    @per_page = per_page.to_i.clamp(1, 200)
  end

  def as_json(audience_health: false)
    scope = campaign.recipients.includes(:contact, :inbox, :execution, :deliveries).order(id: :desc)
    report = page_json(scope)
    return report unless audience_health && campaign.whatsapp?

    phones = report.fetch(:recipients).filter_map { |row| row['phone_number'].presence }.uniq
    report.merge(insights: JrcCampaigns::AudienceInsights.new(campaign).call(phones))
  end

  private

  def page_json(scope)
    total = scope.count
    recipients = scope.offset((page - 1) * per_page).limit(per_page).to_a
    @provider_error_codes = provider_error_codes(recipients)

    {
      timezone: campaign.sending_window['timezone'].presence || 'UTC',
      summary: summary,
      health: health,
      executions: campaign.executions.map { |execution| execution_json(execution) },
      recipients: recipients.map { |recipient| recipient_json(recipient) },
      pagination: pagination(total)
    }
  end

  attr_reader :campaign, :page, :per_page

  def pagination(total)
    { page: page, per_page: per_page, total: total, pages: (total.to_f / per_page).ceil }
  end

  def summary
    JrcCampaigns::Progress.new(campaign.recipients).summary
  end

  def health
    events = campaign.events.order(id: :desc)
    {
      status: campaign.status, scheduled_at: campaign.scheduled_at, approved_at: campaign.approved_at,
      approval_expires_at: campaign.approval_expires_at, approval_valid: campaign.approval_valid?,
      inboxes: inbox_names, error: campaign.last_error,
      last_check: events.find_by(event_type: 'preflight')&.as_json(only: %i[occurred_at payload]),
      last_processing: campaign.recipients.maximum(:updated_at),
      history: recent_events(events)
    }
  end

  def inbox_names
    campaign.sending_inbox_links.map { |link| link.inbox.name }
  end

  def recent_events(events)
    events.where(event_type: %w[launch_recovered monitor_alert publication_pending launch_failed recovery_limit])
          .limit(10).pluck(:occurred_at, :event_type, :payload)
  end

  def execution_json(execution)
    execution.as_json(only: [:id, :run_number, :status, :total_count, :sent_count, :failed_count, :delivered_count, :read_count, :replied_count,
                             :started_at, :completed_at]).merge(JrcCampaigns::Progress.for(execution))
  end

  def provider_error_codes(recipients)
    deliveries = recipients.flat_map(&:deliveries).select { |delivery| delivery.failed? && delivery.external_id.present? }
    return {} if deliveries.empty?

    events = JrcCampaigns::StatusEvent.joins(:inbox)
                                      .where(inboxes: { account_id: campaign.account_id },
                                             inbox_id: deliveries.map(&:inbox_id), external_id: deliveries.map(&:external_id), status: 'failed')
                                      .order(id: :desc)
    codes_by_delivery(events)
  end

  def codes_by_delivery(events)
    events.pluck(:inbox_id, :external_id, :provider_errors).each_with_object({}) do |(inbox_id, external_id, errors), result|
      code = (JrcCampaigns::MarketingRefusal.error(errors) || Array(errors).first).to_h['code'].presence
      result[[inbox_id, external_id]] ||= code.to_s if code
    end
  end

  def recipient_error_code(recipient)
    delivery = recipient.deliveries.select(&:failed?).max_by(&:id)
    @provider_error_codes[[delivery.inbox_id, delivery.external_id]] if delivery
  end

  def recipient_json(recipient)
    recipient.as_json(only: [:id, :name, :phone_number, :email, :destination, :source, :status, :scheduled_at, :sent_at, :delivered_at, :read_at,
                             :replied_at,
                             :failed_at, :error_message]).merge(
                               failure_category: JrcCampaigns::FailureReason.category(recipient.metadata['meta_error_code'], recipient.error_message),
                               error_code: recipient_error_code(recipient) || recipient.metadata['meta_error_code'],
                               contact_id: recipient.contact_id,
                               inbox_id: recipient.inbox_id,
                               inbox_name: recipient.inbox&.name,
                               deliveries: recipient.deliveries.map do |delivery|
                                 delivery.as_json(only: [:id, :step_id, :status, :external_id, :error_message, :metadata])
                               end,
                               execution_number: recipient.execution&.run_number
                             )
  end
end
