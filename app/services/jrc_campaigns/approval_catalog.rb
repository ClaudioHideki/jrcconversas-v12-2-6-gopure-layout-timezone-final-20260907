module JrcCampaigns::ApprovalCatalog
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

  def add_templates(result)
    return unless @include_meta_definitions || campaign.review_snapshot.to_h.dig('configuration', 'meta_templates')

    result['meta_templates'] = campaign.sending_inbox_links.filter_map do |link|
      next unless link.inbox.channel.is_a?(Channel::Whatsapp)

      { 'inbox_id' => link.inbox.id, 'definitions' => campaign.steps.select { |step| step.kind == 'template' }.map do |step|
        JrcCampaigns::TemplateConfiguration.new(inbox: link.inbox, step: step.attributes).validate!
      end }
    end
  end
end
