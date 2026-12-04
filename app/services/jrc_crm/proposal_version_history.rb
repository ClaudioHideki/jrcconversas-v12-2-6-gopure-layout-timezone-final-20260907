class JrcCrm::ProposalVersionHistory
  # Choose one visible revision per lineage, including legacy branched histories.
  # Do this before status filters so an accepted ancestor cannot reappear as a
  # separate proposal while its current revision is awaiting approval.
  def self.current(scope)
    parents = {}
    JrcCrm::ProposalEvent.where(account_id: scope.select(:account_id), event_type: 'duplicated')
                         .order(:id).pluck(:proposal_id, :metadata).each do |id, metadata|
      source = metadata['source_proposal_id']
      parents[id] ||= source.to_i if source.present?
    end
    groups = scope.pluck(:id, :version_number).group_by { |id, _version| lineage_root(id, parents) }
    scope.where(id: groups.values.map { |versions| versions.max_by { |id, version| [version.to_i, id] }.first })
  end

  def self.lineage_root(id, parents)
    visited = []
    while parents[id]
      raise ArgumentError, 'Invalid proposal version lineage' if visited.include?(id)

      visited << id
      id = parents[id]
    end
    id
  end
  private_class_method :lineage_root

  def initialize(proposal)
    @proposal = proposal
    @scope = proposal.account.jrc_crm_proposals
  end

  def root
    current = @proposal
    visited = []
    loop do
      raise ArgumentError, 'Invalid proposal version lineage' if visited.include?(current.id)

      visited << current.id
      source_id = current.events.where(event_type: 'duplicated').order(:id).pick(:metadata)&.dig('source_proposal_id')
      return current unless source_id

      current = @scope.find(source_id)
    end
  end

  def ids
    found = [root.id]
    frontier = found
    until frontier.empty?
      children = JrcCrm::ProposalEvent.where(account_id: @proposal.account_id, event_type: 'duplicated')
                                      .where("metadata ->> 'source_proposal_id' IN (?)", frontier.map(&:to_s)).pluck(:proposal_id)
      frontier = @scope.where(id: children - found).pluck(:id)
      found += frontier
    end
    found
  end
end
