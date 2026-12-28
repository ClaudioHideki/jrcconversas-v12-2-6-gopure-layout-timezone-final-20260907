class JrcCampaigns::FailureReason
  CODES = {
    '131049' => 'marketing', '131026' => 'undeliverable', '130472' => 'experiment', '131050' => 'opt_out',
    '132015' => 'paused_template', '132016' => 'disabled_template', '132001' => 'template',
    '130429' => 'rate', '131048' => 'rate', '131056' => 'rate', '4' => 'rate', '80007' => 'rate',
    '190' => 'auth', '10' => 'auth', '131005' => 'auth', '131052' => 'media', '131053' => 'media',
    '131000' => 'temporary', '131016' => 'temporary', '131057' => 'temporary'
  }.freeze

  def self.category(code, message)
    return CODES[code.to_s] if CODES.key?(code.to_s)

    RULES.find { |pattern, _| pattern.match?(message.to_s) }&.last || 'other'
  end

  RULES = {
    /healthy ecosystem/i => 'marketing',
    /part of an experiment/i => 'experiment',
    /undeliverable|unable to deliver/i => 'undeliverable',
    JrcCampaigns::MarketingRefusal::TEXT => 'opt_out',
    /opt.?out|blacklist|recusou|chosen to stop receiving/i => 'opt_out',
    /arquivo indisponível|mídia inválida|ActiveStorage|armazenamento/i => 'media',
    /invalid (phone )?number|telefone inv[áa]lido|número inválido/i => 'invalid_number',
    /template.*reject/i => 'rejected_template',
    /tempor|timeout|indispon|unavailable/i => 'temporary',
    /internal|intern[ao]|ActiveRecord/i => 'internal',
    /provider|meta|whatsapp|twilio|360dialog|api|token|template|smtp|oauth|e-?mail/i => 'provider'
  }.freeze
end
