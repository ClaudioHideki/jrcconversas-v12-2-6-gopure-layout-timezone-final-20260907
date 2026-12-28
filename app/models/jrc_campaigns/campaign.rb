# == Schema Information
#
# Table name: jrc_campaigns
#
#  id                   :bigint           not null, primary key
#  audience_config      :jsonb            not null
#  audience_type        :string           default("all_contacts"), not null
#  clicked_count        :integer          default(0), not null
#  completed_at         :datetime
#  conversation_mode    :string           default("reply_only"), not null
#  delay_max_seconds    :integer          default(20), not null
#  delay_min_seconds    :integer          default(5), not null
#  delivered_count      :integer          default(0), not null
#  delivery_channel     :string           default("whatsapp"), not null
#  estimated_recipients :integer          default(0), not null
#  failed_count         :integer          default(0), not null
#  follow_up_config     :jsonb            not null
#  last_error           :text
#  last_execution_at    :datetime
#  message_body         :text             default(""), not null
#  metadata             :jsonb            not null
#  name                 :string           not null
#  paused_at            :datetime
#  read_count           :integer          default(0), not null
#  recurrence_config    :jsonb            not null
#  replied_count        :integer          default(0), not null
#  rotation_mode        :string           default("round_robin"), not null
#  scheduled_at         :datetime
#  sending_window       :jsonb            not null
#  sent_count           :integer          default(0), not null
#  started_at           :datetime
#  status               :string           default("draft"), not null
#  trigger_type         :string           default("manual"), not null
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  created_by_id        :bigint
#  inbox_id             :bigint
#
# Indexes
#
#  index_jrc_campaigns_on_account_id                       (account_id)
#  index_jrc_campaigns_on_account_id_and_delivery_channel  (account_id,delivery_channel)
#  index_jrc_campaigns_on_account_id_and_scheduled_at      (account_id,scheduled_at)
#  index_jrc_campaigns_on_account_id_and_status            (account_id,status)
#  index_jrc_campaigns_on_created_by_id                    (created_by_id)
#  index_jrc_campaigns_on_inbox_id                         (inbox_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#  fk_rails_...  (created_by_id => users.id)
#  fk_rails_...  (inbox_id => inboxes.id)
#
class JrcCampaigns::Campaign < ApplicationRecord
  include JrcCampaigns::CampaignValidation

  self.table_name = 'jrc_campaigns'

  belongs_to :account
  belongs_to :inbox, optional: true
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :approved_by, class_name: 'User', optional: true

  has_many :campaign_inboxes, class_name: 'JrcCampaigns::CampaignInbox', dependent: :destroy
  has_many :inboxes, through: :campaign_inboxes
  has_many :steps, -> { order(:position) }, class_name: 'JrcCampaigns::Step', inverse_of: :campaign, dependent: :destroy
  has_many :executions, -> { order(run_number: :desc) }, class_name: 'JrcCampaigns::Execution', inverse_of: :campaign, dependent: :destroy
  has_many :recipients, class_name: 'JrcCampaigns::Recipient', dependent: :destroy
  has_many :events, class_name: 'JrcCampaigns::Event', dependent: :destroy

  accepts_nested_attributes_for :steps, allow_destroy: true
  accepts_nested_attributes_for :campaign_inboxes, allow_destroy: true

  STATUSES = %w[draft scheduled running paused completed canceled].freeze
  TRIGGERS = %w[manual scheduled].freeze
  AUDIENCES = %w[all_contacts label inbox crm_stage sanitized_list].freeze
  ROTATIONS = %w[round_robin least_used priority random weighted].freeze
  CONVERSATION_MODES = %w[reply_only pending open].freeze
  RECURRENCES = %w[none daily weekly monthly custom].freeze
  DELIVERY_CHANNELS = %w[whatsapp email].freeze
  InboxLink = Data.define(:inbox, :weight)

  enum :status, STATUSES.index_with(&:itself)

  validates :name, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :trigger_type, inclusion: { in: TRIGGERS }
  validates :audience_type, inclusion: { in: AUDIENCES }
  validates :rotation_mode, inclusion: { in: ROTATIONS }
  validates :conversation_mode, inclusion: { in: CONVERSATION_MODES }
  validates :delivery_channel, inclusion: { in: DELIVERY_CHANNELS }
  validates :delay_min_seconds, :delay_max_seconds, numericality: { greater_than_or_equal_to: 0 }
  validates :scheduled_at, presence: true, if: -> { trigger_type == 'scheduled' }
  validate :delay_range_is_valid
  validate :sending_window_is_valid
  validate :recurrence_is_valid
  validate :legacy_inbox_belongs_to_account
  validate :audience_confirmation_is_valid, if: :audience_changed?

  before_save :refresh_estimated_recipients, if: :audience_changed?

  def sequence_stage?
    metadata.to_h['sequence_id'].present?
  end

  def sequence_expired?
    sequence_stage? && Time.iso8601(metadata.fetch('expires_at')) <= Time.current
  end

  def launch!
    with_lock { launch_approved! }
  end

  def request_review!
    JrcCampaigns::ApprovalService.new(self).request_review!
  end

  def approve!(user, digest)
    JrcCampaigns::ApprovalService.new(self).approve!(user, digest)
  end

  def approval_valid?
    JrcCampaigns::ApprovalService.new(self).valid?
  end

  def ensure_approved!
    JrcCampaigns::ApprovalService.new(self).ensure_valid!
  end

  def launch_approved!
    ensure_status!('draft')
    ensure_approved!
    raise ActiveRecord::RecordInvalid, self if steps.empty?
    raise ActiveRecord::RecordInvalid, self if sending_inbox_links.empty?

    verify_protections!
    validate_launch_time! if trigger_type == 'scheduled'
    if trigger_type == 'scheduled' && scheduled_at.future?
      update!(status: 'scheduled', last_error: nil)
    else
      update!(status: 'running', started_at: Time.current, paused_at: nil, last_error: nil)
    end
    request_launch_job!
  end

  def request_launch_job!
    events.create!(event_type: 'launch_requested', occurred_at: Time.current,
                   payload: { scheduled_for: scheduled? ? scheduled_at.to_i : nil })
  end

  def validate_launch_time!
    return if sequence_stage? && scheduled_at&.past?
    return if scheduled_at&.future? && JrcCampaigns::ScheduleWindow.new(self).next_time(scheduled_at) == scheduled_at

    errors.add(:scheduled_at, 'escolha um horário futuro dentro da janela de envio')
    raise ActiveRecord::RecordInvalid, self
  end

  def pause!
    with_lock { pause_locked! }
  end

  def paused_schedule?
    paused? && trigger_type == 'scheduled' && !latest_execution&.running?
  end

  def resume!
    with_lock do
      ensure_status!('paused')
      verify_protections!
      if paused_schedule?
        validate_launch_time!
        ensure_approved!
        update!(status: 'scheduled', paused_at: nil)
        request_launch_job!
        next
      end
      events.create!(event_type: 'traffic_resumed', occurred_at: Time.current) if last_error.to_s.start_with?('Pausa preventiva:')
      update!(status: 'running', paused_at: nil, last_error: nil)
    end
    JrcCampaigns::ResumeService.new(self).perform if running?
  end

  def verify_protections!
    JrcCampaigns::QualityPolicy.check!(self)
    verify_media!
  rescue JrcCampaigns::ScheduleGuard::Closed => e
    errors.add(:base, e.message)
    raise ActiveRecord::RecordInvalid, self
  end

  def verify_media!
    JrcCampaigns::MediaGuard.check!(self)
  rescue JrcCampaigns::MediaGuard::Unavailable => e
    errors.add(:base, e.message)
    raise ActiveRecord::RecordInvalid, self
  end

  def cancel!
    update!(status: 'canceled')
    executions.where(status: %w[queued running]).update_all( # rubocop:disable Rails/SkipsModelValidations
      status: 'canceled', completed_at: Time.current
    )
  end

  def enabled_campaign_inboxes
    campaign_inboxes.includes(inbox: :channel).select(&:enabled?)
  end

  def sending_inbox_links
    links = enabled_campaign_inboxes
    return links if links.any?
    return [] unless accepts_sending_inbox?(inbox)

    [InboxLink.new(inbox: inbox, weight: 1)]
  end

  def accepts_sending_inbox?(candidate)
    return false unless candidate && candidate.account_id == account_id
    return true if candidate.channel_type == expected_channel_type

    whatsapp? && (JrcCampaigns::EvolutionConnector.for(candidate).present? || JrcCampaigns::BrokerConnector.for(candidate).present?)
  end

  def evolution_connectors
    sending_inbox_links.filter_map do |link|
      JrcCampaigns::EvolutionConnector.for(link.inbox) if link.inbox.channel_type == 'Channel::Api'
    end
  end

  def broker_connectors
    sending_inbox_links.filter_map do |link|
      JrcCampaigns::BrokerConnector.for(link.inbox) if link.inbox.channel_type == 'Channel::Api'
    end
  end

  def ensure_sender_compatibility!
    reason = sender_error(evolution_connectors, broker_connectors)
    return unless reason

    errors.add(:base, reason)
    raise ActiveRecord::RecordInvalid, self
  end

  def latest_execution
    executions.first
  end

  def whatsapp?
    delivery_channel == 'whatsapp'
  end

  def email?
    delivery_channel == 'email'
  end

  def expected_channel_type
    email? ? 'Channel::Email' : 'Channel::Whatsapp'
  end

  def editable?
    status.in?(%w[draft scheduled]) || paused_schedule?
  end

  def refresh_counters!
    scope = recipients
    update_columns( # rubocop:disable Rails/SkipsModelValidations
      sent_count: scope.where.not(sent_at: nil).count,
      failed_count: scope.where(status: 'failed').count,
      delivered_count: scope.where.not(delivered_at: nil).count,
      read_count: scope.where.not(read_at: nil).count,
      replied_count: scope.where.not(replied_at: nil).count
    )
  end
end
