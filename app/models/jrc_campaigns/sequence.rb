class JrcCampaigns::Sequence < ApplicationRecord
  self.table_name = 'jrc_campaign_sequences'

  belongs_to :account
  belongs_to :inbox
  belongs_to :list, class_name: 'JrcCampaigns::SanitizedList'
  has_many :responses, class_name: 'JrcCampaigns::Response', dependent: :destroy
  validates :name, presence: true, uniqueness: { scope: :account_id }
  LIMIT = 10_000
  validates :offers, length: { in: 1..LIMIT }
  validate :same_account

  def campaigns
    account.jrc_campaigns.where("metadata ->> 'sequence_id' = ?", id.to_s)
  end

  def interested(index)
    excluded = JrcCampaigns::Response.stops(account).pluck(:phone).flat_map { |phone| JrcCampaigns::Response.phone_forms(phone) }
    responses.where(offer_index: index, kind: 'interest').where.not(phone: excluded)
  end

  private

  def same_account
    return if inbox&.account_id == account_id && list&.account_id == account_id

    errors.add(:base, 'A lista e a caixa precisam pertencer à mesma conta.')
  end
end
