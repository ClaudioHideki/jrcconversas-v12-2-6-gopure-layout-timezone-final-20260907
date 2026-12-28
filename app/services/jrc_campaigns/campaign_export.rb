module JrcCampaigns::CampaignExport
  private

  def export_campaign_csv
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

  def export_row(recipient)
    zone = @campaign.sending_window['timezone'].presence || 'UTC'
    dates = %i[scheduled_at sent_at delivered_at read_at replied_at].map { |key| recipient.public_send(key)&.in_time_zone(zone)&.iso8601 }
    [recipient.name, @campaign.delivery_channel, recipient.destination, recipient.phone_number, recipient.email,
     recipient.inbox&.name, recipient.execution&.run_number, recipient.status, *dates, recipient.error_message,
     recipient.processed,
     recipient.metadata.key?('dispatch_recovery'), recipient.metadata['meta_error_code'], @progress[recipient.execution_id]]
  end
end
