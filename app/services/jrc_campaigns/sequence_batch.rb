# New sequence stages have no precomputed audience. Audience resolution stays
# in the existing review flow. Never update an existing stage with bulk SQL.
class JrcCampaigns::SequenceBatch
  def initialize
    @rows = {}
  end

  def add(campaign, link, step)
    [campaign, link, step].each(&:validate!)
    @rows[key(campaign.metadata)] = [attributes(campaign), attributes(link), attributes(step)]
  end

  def flush
    return if @rows.empty?

    campaigns = @rows.values.map(&:first)
    # rubocop:disable Rails/SkipsModelValidations
    ids = JrcCampaigns::Campaign.insert_all!(campaigns, returning: %w[id metadata], record_timestamps: true)
    ids.cast_values.each do |id, metadata|
      _, link, step = @rows.fetch(key(metadata))
      link['campaign_id'] = step['campaign_id'] = id
    end
    JrcCampaigns::CampaignInbox.insert_all!(@rows.values.map(&:second), record_timestamps: true)
    JrcCampaigns::Step.insert_all!(@rows.values.map(&:last), record_timestamps: true)
    # rubocop:enable Rails/SkipsModelValidations
  end

  private

  def attributes(record)
    record.attributes.except('id', 'created_at', 'updated_at')
  end

  def key(metadata)
    metadata.values_at('offer_index', 'phase')
  end
end
