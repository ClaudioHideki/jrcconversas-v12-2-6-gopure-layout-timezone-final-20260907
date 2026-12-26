require 'digest'

class JrcCampaigns::ApprovalService
  CONFIGURATION_FIELDS = %w[delivery_channel name inbox_id trigger_type scheduled_at audience_type audience_config message_body rotation_mode
                            delay_min_seconds delay_max_seconds sending_window conversation_mode recurrence_config follow_up_config].freeze

  def initialize(campaign)
    @campaign = campaign
  end

  def request_review!
    campaign.with_lock do
      reject!('A revisão exige campanha em rascunho ou agendada.') unless campaign.editable?
      campaign.ensure_sender_compatibility!
      @include_meta_definitions = true
      validate_templates!
      entries = review_entries
      validate_entries!(entries)
      snapshot = review_data(entries)
      unless JrcCampaigns::AudienceConfirmation.new(campaign).valid_snapshot?(snapshot['recipients'])
        reject!(JrcCampaigns::AudienceConfirmation::MESSAGE)
      end
      campaign.update!(review_snapshot: snapshot, review_digest: digest(snapshot), approved_digest: nil, approved_by: nil,
                       approved_at: nil, approval_expires_at: nil)
    end
  end

  def approve!(user, expected_digest)
    campaign.with_lock do
      reject!('Somente administradores podem aprovar campanhas.') unless campaign.account.account_users.exists?(user_id: user.id,
                                                                                                                role: :administrator)
      reject!('A aprovação exige campanha em rascunho ou agendada.') unless campaign.editable?
      unless expected_digest.present? && expected_digest == campaign.review_digest && current_review?
        reject!('A revisão está desatualizada. Revise novamente antes de aprovar.')
      end

      check_sequence_time!

      campaign.update!(approved_by: user, approved_at: Time.current, approval_expires_at: approval_deadline, approved_digest: campaign.review_digest)
    end
  end

  def valid?
    campaign.approved_by_id.present? && campaign.approved_at.present? && approval_covers_start? &&
      campaign.approved_digest.present? && campaign.approved_digest == campaign.review_digest && current_review?
  end

  def ensure_valid!
    reject!('A janela da oferta terminou.') if campaign.sequence_expired?
    campaign.ensure_sender_compatibility!
    reject!('Aprovação expirada. Revise e aprove novamente.') if campaign.approval_expires_at&.past?
    return if valid?

    validate_templates!
    reject!('A campanha exige aprovação humana válida. Conteúdo, público ou configuração alterados. Revise e aprove novamente.')
  end

  def verify_catalog!(inbox, catalog)
    local = configuration.fetch('meta_templates').find { |row| row['inbox_id'] == inbox.id }
    local.fetch('definitions').each do |item|
      current = catalog.find { |candidate| candidate.values_at('name', 'language') == item.values_at('name', 'language') }
      reject!('Modelo indisponível. Atualize os modelos da Meta.') unless current && current['status'] == 'APPROVED'
      reject!('Modelo alterado. Sincronize e revise.') unless same_definition?(item, current)
    end
  end

  private

  def same_definition?(first, second)
    [first, second].map do |definition|
      normalized_templates('meta_templates' => [{ 'definitions' => [definition] }])
    end.uniq.one?
  end

  attr_reader :campaign

  def review_entries
    JrcCampaigns::AudienceResolver.new(campaign).entries
  end

  def review_sequence!(entries)
    check_sequence_time!
    reject!('Ainda não há destinatários aptos para esta etapa.') if entries.empty?
    campaign.estimated_recipients = entries.size
  end

  def check_sequence_time!
    return unless campaign.sequence_stage?

    reject!('A janela desta etapa terminou.') if campaign.sequence_expired?
  end

  def approval_covers_start?
    expiry = campaign.approval_expires_at
    return false unless expiry&.future?

    campaign.trigger_type != 'scheduled' || (campaign.scheduled_at.present? && expiry > campaign.scheduled_at)
  end

  def approval_deadline
    start = campaign.scheduled_at if campaign.trigger_type == 'scheduled'
    deadline = [Time.current, start].compact.max + 48.hours
    return deadline unless campaign.sequence_stage?

    [deadline, Time.iso8601(campaign.metadata.fetch('expires_at'))].min
  end

  def current_review?
    snapshot = campaign.review_snapshot
    snapshot.present? && same_configuration?(snapshot.fetch('configuration', {})) && digest(snapshot) == campaign.review_digest &&
      JrcCampaigns::AudienceConfirmation.new(campaign).valid_snapshot?(snapshot['recipients'])
  rescue ArgumentError, ActiveRecord::RecordNotFound
    false
  end

  def same_configuration?(original)
    normalized_templates(original) == normalized_templates(configuration)
  end

  # Compare copies only. The signature still covers the original, unmodified snapshot.
  def normalized_templates(config)
    result = config.deep_dup
    Array(result['meta_templates']).each do |item|
      Array(item['definitions']).each do |definition|
        Array(definition['components']).each do |component|
          next unless component['type'].to_s.casecmp?('HEADER') && component['format'].to_s.casecmp?('IMAGE')

          example = component['example']
          example.delete('header_handle') if example.is_a?(Hash)
        end
      end
    end
    result
  end

  def configuration
    result = campaign.as_json(only: CONFIGURATION_FIELDS).merge(
      'steps' => campaign.steps.order(:position, :id).map { |step| step.as_json.except('created_at', 'updated_at') },
      'inboxes' => campaign.campaign_inboxes.order(:position, :id).map { |link| link.as_json.except('created_at', 'updated_at') }
    )
    result['sequence'] = campaign.metadata if campaign.sequence_stage?
    add_connectors(result)
    add_templates(result)
    if @include_meta_definitions || campaign.review_snapshot.to_h.dig('configuration', 'sender_identity')
      result['sender_identity'] = JrcCampaigns::SenderIdentity.new(campaign).signature
    end
    result
  end

  def validate_excel_fields!(entries)
    fields = campaign.steps.select { |step| step.kind == 'template' }.flat_map do |step|
      [step.template_params, step.inbox_overrides].to_json.scan(/\{\{\s*planilha\.(v\d+)\s*\}\}/).flatten
    end.uniq
    return if fields.empty?
    return if entries.all? { |entry| fields.all? { |field| entry.metadata.to_h.dig(:excel_variables, field).present? } }

    reject!('Há destinatários sem os valores da planilha. Confira as variáveis da mensagem.')
  end

  def validate_templates!
    campaign.sending_inbox_links.each do |link|
      campaign.steps.select { |step| step.kind == 'template' }.each do |step|
        JrcCampaigns::TemplateConfiguration.new(inbox: link.inbox, step: step.attributes).payload
      rescue ArgumentError, ActiveRecord::RecordNotFound => e
        reject!(e.message)
      end
    end
  end

  def digest(value)
    Digest::SHA256.hexdigest(canonical(value).to_json)
  end

  def canonical(value)
    case value
    when Hash then value.sort.to_h.transform_values { |item| canonical(item) }
    when Array then value.map { |item| canonical(item) }
    else value
    end
  end

  def reject!(message)
    campaign.errors.add(:base, message)
    raise ActiveRecord::RecordInvalid, campaign
  end

  def review_data(entries)
    {
      'configuration' => configuration,
      'recipients' => entries.map do |entry|
        { 'contact_id' => entry.contact&.id, 'name' => entry.name, 'phone_number' => entry.phone_number,
          'email' => entry.email, 'destination' => entry.destination(campaign.delivery_channel),
          'source' => entry.source, 'metadata' => entry.metadata }
      end
    }
  end

  def add_connectors(result)
    connectors = campaign.evolution_connectors
    result['evolution_connectors'] = connectors.map(&:public_configuration) if connectors.any?
    brokers = campaign.broker_connectors
    return unless brokers.any?

    result['broker_connectors'] = brokers.map do |connector|
      connector.public_configuration.merge('identity_revision' => connector.transport(campaign.created_by).fetch('identityRevision'))
    end
  end

  def add_templates(result)
    return unless @include_meta_definitions || campaign.review_snapshot.to_h.dig('configuration', 'meta_templates')

    result['meta_templates'] = campaign.sending_inbox_links.filter_map do |link|
      next unless link.inbox.channel.is_a?(Channel::Whatsapp)

      { 'inbox_id' => link.inbox.id, 'definitions' => campaign.steps.select { |step| step.kind == 'template' }.map do |step|
        JrcCampaigns::TemplateConfiguration.new(inbox: link.inbox, step: step.attributes).validate!
      end }
    end
  end

  def validate_entries!(entries)
    reject!(JrcCampaigns::AudienceConfirmation::MESSAGE) unless JrcCampaigns::AudienceConfirmation.new(campaign).valid_entries?(entries)
    review_sequence!(entries) if campaign.sequence_stage?
    validate_excel_fields!(entries)
  end
end
