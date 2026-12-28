# Never infer individual additions from a legacy count alone.
class JrcCampaigns::AudienceReview
  def initialize(campaign)
    @campaign = campaign
  end

  def open(token)
    campaign.with_lock do
      raise ActiveRecord::RecordInvalid, campaign unless campaign.editable?

      @preview = JrcCampaigns::AudienceResolver.new(campaign).preview
      @rows = JrcCampaigns::AudienceConfirmation.rows_for(@preview[:entries], campaign.delivery_channel)
      @current = JrcCampaigns::AudienceConfirmation.fingerprint(@rows)
      next changes unless confirmed?(token)

      update_selection! if changed? && !campaign.sequence_stage?
      build_review!
    end
  end

  private

  attr_reader :campaign

  def build_review!
    campaign.request_review!
    return if JrcCampaigns::AudienceConfirmation.fingerprint(snapshot_rows) == @current

    campaign.errors.add(:base, JrcCampaigns::AudienceConfirmation::MESSAGE)
    raise ActiveRecord::RecordInvalid, campaign
  end

  def snapshot_rows
    JrcCampaigns::AudienceConfirmation.new(campaign).snapshot_rows(campaign.review_snapshot.fetch('recipients'))
  end

  def previous
    campaign.audience_config['selection_confirmation'].presence
  end

  def baseline
    stored = campaign.metadata.to_h['audience_baseline']
    snapshot = snapshot_rows if campaign.review_snapshot.to_h['recipients']
    [stored, snapshot].compact.find do |rows|
      previous ? previous == JrcCampaigns::AudienceConfirmation.fingerprint(rows) : rows.size == campaign.estimated_recipients
    end
  end

  def changed?
    return false if campaign.sequence_stage? && campaign.review_digest.blank?
    return previous != @current if previous

    baseline.nil? || baseline.sort != @rows.sort
  end

  def signature
    [campaign.account_id, campaign.id, campaign.status, campaign.updated_at.iso8601(6), campaign.approved_digest, previous, @current].to_json
  end

  def verifier
    Rails.application.message_verifier('campaign-audience-review')
  end

  def confirmed?(token)
    return false if @rows.empty?
    return valid_token?(token) if token.present?
    return false if changed?
    return false if campaign.scheduled? || campaign.approved_digest.present?

    true
  end

  def valid_token?(token)
    can_confirm? && token.is_a?(String) && verifier.verified(token) == signature
  end

  def previous_count
    previous&.fetch('count') || campaign.estimated_recipients
  end

  def can_confirm?
    @rows.any? && (campaign.draft? || !changed?)
  end

  def exclusions
    reasons = @preview[:rejections].pluck(:reason).tally
    blocked = reasons.delete('Destinatário na blacklist.')
    reasons['Lista de bloqueio'] = blocked if blocked
    { reasons: reasons, duplicates: @preview[:duplicate_count],
      excluded: @preview[:manually_excluded_count] }
  end

  def changes
    old = baseline
    removed = old - @rows if old
    added = @rows - old if old
    {
      previous: previous_count, current: @rows.size,
      removed: removed&.size, added: added&.size, changed: changed?,
      removed_rows: removed, added_rows: added,
      token: (verifier.generate(signature, expires_in: 20.minutes) if can_confirm?)
    }.merge(exclusions)
  end

  def update_selection!
    campaign.update!(audience_config: campaign.audience_config.merge('selection_confirmation' => @current),
                     approved_digest: nil, approved_at: nil, approved_by: nil, approval_expires_at: nil)
  end
end
