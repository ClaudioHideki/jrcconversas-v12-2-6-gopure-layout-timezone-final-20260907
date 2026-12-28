# Synthetic source for the public GoPure historical migration contract.
# Uses the application's real ownership, SLA and persistence validations.
class GoPureHistoricalImport
  TYPES = {
    'service_desk_tickets' => JrcServiceDesk::Ticket,
    'service_desk_events' => JrcServiceDesk::TicketEvent,
    'service_desk_sla_snapshots' => JrcServiceDesk::SlaSnapshot,
    'service_desk_sla_milestones' => JrcServiceDesk::SlaMilestone
  }.freeze

  def initialize(account, admin)
    @account = account
    @admin = admin
  end

  def preview(domain, row)
    digest = Digest::SHA256.hexdigest(row.to_json)
    batch = JrcMigrations::Batch.create!(account: @account, created_by: @admin, domain: domain, source: 'fixture', source_digest: digest)
    item = batch.items.build(account: @account, raw_data: row, legacy_id: row.fetch('legacy_id'), source_digest: digest)
    error = rejection(item)
    item.update!(decision: error ? 'reject' : 'create', error_code: error)
    batch
  end

  def apply(batch)
    batch.with_lock do
      item = batch.items.first!
      raise ArgumentError unless batch.account == @account && batch.created_by == @admin && item.decision == 'create' && !rejection(item)

      record = build_record(item)
      record.save!(context: :historical_migration)
      persist_mapping(item, record)
      item.update!(status: 'applied', target_id: record.id)
    end
  end

  private

  def mappings(domain)
    JrcMigrations::Mapping.where(account: @account, source: 'fixture', domain: domain)
  end

  def rejection(item)
    if mappings(item.batch.domain).exists?(legacy_id: item.legacy_id)
      return item.batch.domain == 'service_desk_events' ? 'APPEND_ONLY_DESTINATION' : 'EXISTING_IDENTITY'
    end

    'INVALID_ROW' unless build_record(item).valid?(:historical_migration)
  end

  def build_record(item)
    row = item.raw_data
    model = TYPES.fetch(item.batch.domain)
    attrs = row.slice(*model.column_names).except('id', 'account_id')
    attrs['ticket_id'] = mappings('service_desk_tickets').find_by!(legacy_id: row['ticket_legacy_id']).target_id if row['ticket_legacy_id']
    if row['sla_snapshot_legacy_id']
      attrs['sla_snapshot_id'] = mappings('service_desk_sla_snapshots').find_by!(legacy_id: row['sla_snapshot_legacy_id']).target_id
    end
    model.new(attrs.merge('account_id' => @account.id))
  end

  def persist_mapping(item, record)
    mappings(item.batch.domain).create!(
      batch: item.batch, legacy_id: item.legacy_id, target_id: record.id, source_digest: item.source_digest,
      source_updated_at: Time.iso8601(item.raw_data.fetch('updated_at')), target_digest: Digest::SHA256.hexdigest(record.attributes.to_json)
    )
  end
end
