class JrcCampaigns::PhoneNormalizer
  # The campaign CSV contract accepts Brazilian mobile numbers with a DDD.
  # An explicit international prefix must never be reinterpreted.
  def self.for_import(value)
    normalized = call(value)
    return normalized if value.to_s.strip.start_with?('+')
    return normalized unless normalized.match?(/\A\+[1-9]\d9[6-9]\d{7}\z/)

    "+55#{normalized.delete_prefix('+')}"
  end

  def self.call(value)
    digits = value.to_s.gsub(/\D/, '')
    return '' if digits.blank?

    "+#{digits}"
  end
end
