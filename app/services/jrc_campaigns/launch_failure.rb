class JrcCampaigns::LaunchFailure
  def self.message(error)
    case error
    when JrcCampaigns::MediaGuard::Unavailable, JrcCampaigns::ScheduleGuard::Closed then error.message
    when ActiveRecord::RecordInvalid then error.record.errors.full_messages.join(', ').first(400)
    when ActiveRecord::StatementInvalid then 'Falha de banco. Verifique a conexão.'
    when Whatsapp::TemplateSyncService::Error then 'Meta indisponível. Confira a conexão e o catálogo.'
    when Redis::BaseError then 'Redis indisponível. Confira a fila de envio.'
    else connection_message(error)
    end
  end

  def self.connection_message(error)
    case error.class.name
    when /Storage|S3/ then 'Mídia indisponível. Verifique o armazenamento.'
    when /Timeout|Connection|Faraday/ then 'Conexão temporariamente indisponível. Verifique o provedor.'
    else 'Falha interna. Consulte o histórico e valide novamente.'
    end
  end

  def self.record(campaign, state, error)
    campaign.reload.with_lock do
      next unless campaign.attributes.slice(*state.keys) == state
      next if campaign.latest_execution&.running?

      reason = message(error)
      campaign.update!(last_error: reason)
      alert(campaign, 'launch_failed', reason)
    end
  end

  def self.alert(campaign, kind, reason)
    event = campaign.events.create!(event_type: kind, occurred_at: Time.current, payload: { reason: reason })
    campaign.account.account_users.where(role: :administrator).pluck(:user_id).each do |uid|
      key = "campaign-#{campaign.id}-#{campaign.scheduled_at.to_i}-#{kind}-#{Digest::SHA256.hexdigest(reason)}"
      JrcNico::Notice.find_or_create_by!(account_id: campaign.account_id, user_id: uid, event_key: key) do |notice|
        notice.kind = 'attention'
        notice.body = "Campanhas · #{campaign.name} — #{reason}"
        notice.metadata = { campaign_id: campaign.id, event_id: event.id }
      end
    end
  end
end
