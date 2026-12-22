# One snapshot per preview, never used to authorize dispatch.
class JrcCampaigns::ListEligibility
  def self.for(campaign, entries)
    return unless campaign.whatsapp? && campaign.audience_type == 'sanitized_list'

    new(campaign.account, entries.map { |entry| JrcCampaigns::PhoneNormalizer.call(entry.phone_number) })
  end

  def self.reason(snapshot, account, destination, contact)
    return snapshot.rejection_reason(destination) if snapshot

    JrcCampaigns::EligibilityPolicy.new(account: account, phone_number: destination, contact: contact, purpose: 'whatsapp_campaigns').rejection_reason
  end

  def initialize(account, destinations)
    numbers = destinations.uniq
    forms = numbers.flat_map { |number| JrcCampaigns::Response.phone_forms(number) }.uniq
    @stops = JrcCampaigns::Response.stops(account).where(phone: forms).pluck(:phone).to_set
    @blocked = account.contacts.where(blocked: true).pluck(:phone_number).to_set { |phone| JrcCampaigns::PhoneNormalizer.call(phone) }
    records = JrcCampaigns::Consent.where(account: account, phone_number: numbers)
    @revoked = records.where.not(revoked_at: nil).pluck(:phone_number).to_set - records.active.pluck(:phone_number)
  end

  def rejection_reason(phone)
    return 'Telefone inválido.' unless phone.match?(/\A\+[1-9]\d{7,14}\z/)
    return 'Promoções recusadas.' if JrcCampaigns::Response.phone_forms(phone).any? { |form| @stops.include?(form) }
    return 'Contato bloqueado.' if @blocked.include?(phone)
    return 'Consentimento positivo revogado para este destinatário.' if @revoked.include?(phone)

    nil
  end
end
