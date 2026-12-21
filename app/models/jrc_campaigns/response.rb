class JrcCampaigns::Response < ApplicationRecord
  self.table_name = 'jrc_campaign_responses'

  belongs_to :sequence, class_name: 'JrcCampaigns::Sequence'
  belongs_to :account
  validates :kind, inclusion: { in: %w[interest stop] }
  validates :phone, format: { with: /\A\+[1-9]\d{7,14}\z/ }
  scope :stops, ->(account) { where(account: account, kind: 'stop') }

  def self.phone_forms(phone)
    return [] if phone.blank?
    return [phone] unless phone.match?(/\A\+55\d{2}(?:9)?[6-9]\d{7}\z/)

    ["#{phone[0, 5]}#{phone.last(8)}", "#{phone[0, 5]}9#{phone.last(8)}"]
  end

  def self.stopped?(account, phone)
    stops(account).exists?(phone: phone_forms(phone))
  end
end
