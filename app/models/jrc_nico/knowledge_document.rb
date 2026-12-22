# == Schema Information
#
# Table name: jrc_nico_knowledge_documents
#
#  id               :bigint           not null, primary key
#  approved_at      :datetime
#  body             :text             not null
#  customer_visible :boolean          default(FALSE), not null
#  title            :string           not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  approved_by_id   :bigint
#  author_id        :bigint           not null
#
# Indexes
#
#  idx_nico_approved_knowledge                           (account_id,approved_at)
#  index_jrc_nico_knowledge_documents_on_account_id      (account_id)
#  index_jrc_nico_knowledge_documents_on_approved_by_id  (approved_by_id)
#  index_jrc_nico_knowledge_documents_on_author_id       (author_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (approved_by_id => users.id) ON DELETE => cascade
#  fk_rails_...  (author_id => users.id) ON DELETE => cascade
#
class JrcNico::KnowledgeDocument < ApplicationRecord
  self.table_name = 'jrc_nico_knowledge_documents'
  belongs_to :account
  belongs_to :author, class_name: 'User'
  belongs_to :approved_by, class_name: 'User', optional: true

  validates :title, presence: true, length: { maximum: 200 }
  validates :body, presence: true, length: { maximum: 20_000 }
  validates :approved_by, presence: true, if: :approved_at?
  validates :audience, inclusion: { in: %w[internal campaigns both] }
  validates :source_name, length: { maximum: 255 }
  validates :campaign_answers, length: { maximum: 10_000 }
  validate :valid_answers
  scope :active_sources, lambda {
    where.not(approved_at: nil).where(archived_at: nil, disabled_at: nil)
         .where('expires_on IS NULL OR expires_on >= ?', Time.current.in_time_zone('America/Sao_Paulo').to_date)
  }
  # All existing operator readers use approved. Campaign text is a separate projection.
  scope :approved, -> { active_sources.where(audience: %w[internal both]) }
  scope :for_campaigns, -> { active_sources.where(audience: %w[campaigns both]) }
  before_update :invalidate_changed_approval

  # Keep the full record for digest validation, but send relevant passages to the model.
  def self.matching(query)
    headline = sanitize_sql_array([<<~SQL.squish, query])
      ts_headline('portuguese', body, plainto_tsquery('portuguese', ?),
                  'MaxFragments=3, MaxWords=55, MinWords=15, StartSel=**, StopSel=**') AS passage
    SQL
    approved.where("to_tsvector('portuguese', title || ' ' || body) @@ plainto_tsquery('portuguese', ?)", query)
            .select('*', Arel.sql(headline))
  end

  def excerpt(limit)
    body.length <= limit ? body : passage.first(limit)
  end

  def digest
    fields = customer_visible ? [title, body, true] : [title, body]
    fields += [audience, source_name, expires_on, campaign_answers, previous_id] if audience != 'internal' || source_name || expires_on || previous_id
    Digest::SHA256.hexdigest(fields.to_json)
  end

  def answers
    campaign_answers.to_s.lines.map(&:strip).reject(&:empty?).map do |line|
      question, answer = line.split('=>', 2)
      [JrcCampaigns::SequenceReply.normalize(question), answer.to_s.strip]
    end
  end

  def self.answer_for(account, question)
    matches = where(account: account).for_campaigns.flat_map(&:answers).select { |key, _| key == question }.map(&:last).uniq
    matches.first if matches.one?
  end

  private

  def valid_answers
    return if audience == 'internal'
    return if answers.any? && answers.all? { |key, reply| valid_pair?(key, reply) }

    errors.add(:campaign_answers, :invalid)
  end

  def valid_pair?(key, reply)
    key.present? && reply.present? && reply.size <= 1000 && !reply.match?(%r{https?://|www\.|session_id}i)
  end

  def invalidate_changed_approval
    return unless changes_to_save.keys.intersect?(%w[title body customer_visible audience source_name expires_on campaign_answers])

    self.approved_at = nil
    self.approved_by = nil
  end
end
