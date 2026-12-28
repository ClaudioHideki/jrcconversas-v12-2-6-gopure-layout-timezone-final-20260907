module GopureRelationshipSummary
  private

  def prepare_relationship_context
    return unless params[:include_relationship_summary] == 'true'

    prepare_statistics
    prepare_owners
  end

  def prepare_statistics
    base = resolved_contacts
    timezone = Time.find_zone(Current.account.reporting_timezone) || Time.zone
    month_start = timezone.now.beginning_of_month
    @relationship_statistics = {
      total: base.count, new_this_month: base.where(created_at: month_start..).count,
      without_interaction: base.where(last_activity_at: nil).count, customers: base.where(contact_type: 'customer').count
    }
  end

  def prepare_owners
    @relationship_owners = Hash.new { |hash, key| hash[key] = [] }
    return unless Current.account.feature_enabled?('jrc_crm')

    ids = @contacts.map(&:id)
    [Current.account.jrc_crm_leads, Current.account.jrc_crm_deals].each do |scope|
      scope.where(contact_id: ids).joins(:owner).pluck(:contact_id, 'users.id', 'users.name').each do |contact_id, id, name|
        @relationship_owners[contact_id] << { id: id, name: name }
      end
    end
    @relationship_owners.transform_values!(&:uniq)
  end
end
