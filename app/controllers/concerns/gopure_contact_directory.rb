module GopureContactDirectory
  private

  def matching_contacts(search_value)
    contacts = Current.account.contacts.where(
      'name ILIKE :search OR email ILIKE :search OR phone_number ILIKE :search OR ' \
      "contacts.identifier ILIKE :search OR additional_attributes->>'company_name' ILIKE :search",
      search: "%#{Contact.sanitize_sql_like(search_value)}%"
    )
    if Current.account.respond_to?(:companies)
      companies = Current.account.companies.where('name ILIKE ?', "%#{Contact.sanitize_sql_like(search_value)}%")
      contacts = contacts.or(Current.account.contacts.where(company_id: companies.select(:id)))
    end
    match_phone(contacts, normalized_phone_candidates(search_value))
  end

  def match_phone(contacts, phone_candidates)
    if phone_candidates.any?
      normalized_phone_scope = Current.account.contacts.where(
        "REGEXP_REPLACE(phone_number, '[^0-9]', '', 'g') IN (?)",
        phone_candidates
      )
      contacts = contacts.or(normalized_phone_scope)
    end
    contacts
  end

  def add_missing_address(field)
    parameter = "#{field}_if_missing"
    email = field == :email
    address = email ? JrcCustomers::Identity.email(params[parameter]) : JrcCustomers::Identity.phone(params[parameter], country: 'BR')
    raise ActionController::ParameterMissing, parameter if address.blank?

    store_missing_address(field, address, email)
  end

  def store_missing_address(field, address, email)
    @contact.with_lock do
      next if @contact[field] == address

      if @contact[field].present?
        code = email ? 'contact_email_already_set' : 'contact_phone_already_set'
        next render_error({ code: code }, :conflict)
      end

      lookup = { (email ? :email : :phone) => address }
      if JrcCustomers::IdentityResolver.new(account: Current.account).call(**lookup, exclude_id: @contact.id).exists?
        @contact.errors.add(field, :taken)
        raise ActiveRecord::RecordInvalid, @contact
      end

      @contact.update!(field => address)
    end
  end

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

  def directory_contacts(contacts)
    return contacts if params[:directory_view].blank?

    authorize :directory, :access?, policy_class: JrcCustomers::DirectoryPolicy if params[:directory_view] != 'people'
    JrcCustomers::ContactQuery.new(account: Current.account, scope: contacts, query: nil, view: params[:directory_view]).call
  end

  # TODO: Move this to a finder class
  def resolved_contacts
    return @resolved_contacts if @resolved_contacts

    @resolved_contacts = Current.account.contacts.resolved_contacts(use_crm_v2: Current.account.feature_enabled?('crm_v2'))

    @resolved_contacts = @resolved_contacts.tagged_with(params[:labels], any: true) if params[:labels].present?
    @resolved_contacts = directory_contacts(@resolved_contacts)
    @resolved_contacts
  end

  def normalized_phone_candidates(value)
    digits = value.gsub(/[^0-9]/, '')
    return [] unless digits.length.between?(10, 13)

    candidates = [digits]
    candidates << digits.delete_prefix('55') if digits.start_with?('55') && digits.length.between?(12, 13)
    candidates << "55#{digits}" if digits.length.between?(10, 11)
    candidates.uniq
  end

  def set_current_page
    @current_page = [params[:page].to_i, 1].max
  end

  def fetch_contacts(contacts)
    contacts = directory_contacts(contacts)
    contacts = ::Contacts::RelationshipFilter.new(contacts, Current.account, params).call
    # Build includes hash to avoid separate query when contact_inboxes are needed
    includes_hash = { avatar_attachment: [:blob] }
    includes_hash[:contact_inboxes] = { inbox: :channel } if @include_contact_inboxes

    filtrate(contacts)
      .includes(includes_hash)
      .order(id: :asc)
      .page(@current_page)
      .per(self.class::RESULTS_PER_PAGE)
  end

  def fetch_contacts_with_has_more(contacts)
    contacts = directory_contacts(contacts)
    contacts = ::Contacts::RelationshipFilter.new(contacts, Current.account, params).call
    includes_hash = { avatar_attachment: [:blob] }
    includes_hash[:contact_inboxes] = { inbox: :channel } if @include_contact_inboxes

    # Calculate offset manually to fetch one extra record for has_more check
    offset = (@current_page.to_i - 1) * self.class::RESULTS_PER_PAGE
    results = filtrate(contacts)
              .includes(includes_hash)
              .order(id: :asc)
              .offset(offset)
              .limit(self.class::RESULTS_PER_PAGE + 1)
              .to_a

    @has_more = results.size > self.class::RESULTS_PER_PAGE
    results = results.first(self.class::RESULTS_PER_PAGE) if @has_more
    @contacts_count = contacts.count
    results
  end
end
