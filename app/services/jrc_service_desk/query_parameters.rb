# frozen_string_literal: true

# Whitelist shared by list and KPI queries. Values are selectors, never grants.
class JrcServiceDesk::QueryParameters
  IDS = %w[unit_id operator_company_id status_id priority_id category_id queue_id assignee_id team_id customer_segment_id customer_company_id].freeze
  KEYS = (IDS + %w[q page per_page mine source sort phase assignment created_from created_to attention]).freeze
  SORTS = %w[updated_at_desc created_at_desc created_at_asc].freeze
  CATALOG_KEYS = %w[q page per_page unit_id operator_company_id team_id queue_id company_id sort].freeze
  SELECTORS = {
    'sort' => [SORTS, 'Invalid sort'],
    'mine' => [%w[true], 'Invalid personal filter'],
    'attention' => [%w[breached unassigned], 'Invalid attention filter'],
    'phase' => [%w[active open waiting resolved closed cancelled finished archived], 'Invalid phase filter'],
    'assignment' => [%w[unassigned], 'Invalid assignment filter']
  }.freeze

  attr_reader :values

  def initialize(input = {}, catalog: false)
    allowed = catalog ? CATALOG_KEYS : KEYS
    @values = JrcServiceDesk::Input.attributes(input, allowed).reject { |_key, value| value.nil? || value == '' }
    normalize_scalar_filters!(catalog)
    @values['page'] = integer(@values.fetch('page', 1), 1_000_000)
    @values['per_page'] = integer(@values.fetch('per_page', 20), 100)
    validate_selectors!
    validate_dates!
    validate_text!
  end

  def [](key)
    values[key.to_s]
  end

  def page
    self['page']
  end

  def per_page
    self['per_page']
  end

  def offset
    (page - 1) * per_page
  end

  private

  def normalize_scalar_filters!(catalog)
    @values.each do |key, value|
      raise ArgumentError, 'Scalar filters required' unless value.is_a?(String) || value.is_a?(Integer)

      @values[key] = JrcServiceDesk::Input.id(value) if IDS.include?(key) || (catalog && %w[team_id company_id].include?(key))
    end
  end

  def validate_selectors!
    SELECTORS.each do |key, (allowed, message)|
      raise ArgumentError, message if @values[key] && allowed.exclude?(@values[key])
    end
    raise ArgumentError, 'Personal and unassigned filters are mutually exclusive' if @values['mine'] && @values['assignment']
  end

  def validate_dates!
    from, to = @values.values_at('created_from', 'created_to')
    [from, to].compact.each { |value| validate_date!(value) }
    raise ArgumentError, 'A data final deve ser igual ou posterior à data inicial' if [from, to].none?(&:nil?) && from > to
  end

  def validate_date!(value)
    raise ArgumentError, 'Use uma data no formato AAAA-MM-DD' unless value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

    Date.iso8601(value)
  end

  def validate_text!
    %w[q source].each do |key|
      next unless @values[key]

      raise ArgumentError, 'Invalid text filter' unless @values[key].is_a?(String) && @values[key].length <= (key == 'q' ? 200 : 40)

      @values[key] = @values[key].strip
    end
  end

  def integer(value, maximum)
    result = JrcServiceDesk::Input.id(value)
    raise ArgumentError, 'Pagination outside supported range' if result > maximum

    result
  end
end
