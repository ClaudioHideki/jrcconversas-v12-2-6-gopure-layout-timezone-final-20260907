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

    case message.to_s
    when /healthy ecosystem/i then 'marketing'
    when /part of an experiment/i then 'experiment'
    when /undeliverable|unable to deliver/i then 'undeliverable'
    when /opt.?out|blacklist|recusou|chosen to stop receiving/i then 'opt_out'
    when /invalid (phone )?number|telefone inv[áa]lido|número inválido/i then 'invalid_number'
    when /template.*reject/i then 'rejected_template'
    when /tempor|timeout|indispon|unavailable/i then 'temporary'
    when /internal|intern[ao]|ActiveRecord/i then 'internal'
    when /provider|meta|whatsapp|twilio|360dialog|api|token|template|smtp|oauth|e-?mail/i then 'provider'
    else 'other'
    end
  end
end
