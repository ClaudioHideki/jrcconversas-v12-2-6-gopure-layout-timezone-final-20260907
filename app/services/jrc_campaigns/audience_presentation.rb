module JrcCampaigns::AudiencePresentation
  private

  def audience_preview_json(campaign, recipient_options = {})
    preview = JrcCampaigns::AudienceResolver.new(campaign).preview
    response = preview.except(:entries, :selectable_entries).merge(
      selection_confirmation: JrcCampaigns::AudienceConfirmation.for_entries(preview[:entries], campaign.delivery_channel),
      sample: filter_recipient_entries(preview[:entries], recipient_options[:sample_search]).first(20).map do |entry|
        recipient_json(entry, selected: true)
      end
    )
    return response unless ActiveModel::Type::Boolean.new.cast(recipient_options[:include_recipients])

    paginated_preview(response, preview, recipient_options)
  end

  def paginated_preview(response, preview, recipient_options)
    entries = filter_recipient_entries(preview[:selectable_entries], recipient_options[:recipient_search])
    page = [recipient_options[:recipient_page].to_i, 1].max
    per_page = page_size(recipient_options)
    total = entries.size
    selected_keys = preview[:entries].to_set(&:selection_key)
    response.merge(
      recipients: entries.slice((page - 1) * per_page, per_page).to_a.map do |entry|
        recipient_json(entry, selected: selected_keys.include?(entry.selection_key))
      end,
      recipient_pagination: {
        page: page,
        per_page: per_page,
        total: total,
        total_pages: [(total.to_f / per_page).ceil, 1].max
      }
    )
  end

  def page_size(options)
    (options[:recipient_per_page].presence || 50).to_i.clamp(1, 100)
  end

  def recipient_preview_params
    params.permit(:sample_search, :include_recipients, :recipient_search, :recipient_page, :recipient_per_page)
  end

  def filter_recipient_entries(entries, search)
    query = search.to_s.strip.downcase
    return entries if query.blank?

    entries.select do |entry|
      [entry.name, entry.phone_number, entry.email].compact.any? { |value| value.to_s.downcase.include?(query) }
    end
  end

  def recipient_json(entry, selected:)
    {
      selection_key: entry.selection_key,
      contact_id: entry.contact&.id,
      name: entry.name,
      phone_number: entry.phone_number,
      email: entry.email,
      source: entry.source,
      selected: selected
    }.merge(entry.metadata.to_h.slice(:excel_variables))
  end
end
