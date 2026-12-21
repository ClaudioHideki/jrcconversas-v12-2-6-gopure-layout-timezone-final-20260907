class JrcNico::OfferDialogue
  HUMAN = /\b(?:atendente|humano|humana|pessoa|equipe|suporte|falar com alguem|reclamacao|reembolso|cancelar|estorno)\b/
  INCIDENT = /\b(?:erro|problema|falha|quebrado|invalido|defeito|atrasou|nao\x20
               (?:abre|funciona|consigo|chegou|recebi|veio|ganhei|encontrei|carrega|aparece))\b/x
  HEALTH = /\b(?:cura|tratamento|gravida|gestante|dose|dosagem|saude|remedio|medicamento|doenca|contraindicacao|tomar|emagrece)\b/
  SOCIAL = {
    'identity' => /\A(?:(?:quem (?:e )?(?:voce|vc|tu)|(?:voce|vc) e quem)|(?:voce |vc )?e (?:um |uma )?(?:robo|bot|ia|assistente virtual))\z/,
    'greeting' => /\A(?:oi+|ola|bom dia|boa tarde|boa noite|tudo (?:bem|bom|certo)|como (?:vai|voce esta|vc ta))\z/,
    'thanks' => /\A(?:muito |ok )?(?:obrigad[oa]|valeu|brigad[oa]|agradeco|obg)\z/,
    'products' => /\A(?:quais?|qual|que|quais\x20sao\x20os)\x20(?:os\x20)?produtos?(?:\x20(?:voces|vcs|voce|vc|nos))?
                    (?:\x20(?:tem|temos|vendem|disponiveis|na\x20oferta|em\x20promocao))?\z/x
  }.freeze

  REPLIES = {
    'identity' => 'Sou o NICO, assistente virtual da GoPure. 😊 Posso ajudar com a oferta ou chamar uma pessoa da equipe.',
    'greeting' => 'Oi! 😊 Como posso ajudar com a Oferta Relâmpago da GoPure?',
    'thanks' => 'Eu que agradeço! 💚 Se tiver mais alguma dúvida sobre a oferta, estou por aqui.',
    'clarify' => 'Pode me contar um pouco mais? 😊 Posso ajudar com o produto da oferta, preço, desconto, horário ou link.',
    'health' => 'Não posso orientar sobre saúde ou uso de suplementos. Para essas dúvidas, consulte um profissional de saúde.'
  }.freeze

  def self.handoff?(text)
    HUMAN.match?(text) || INCIDENT.match?(text) || text.match?(/\b(?:meu pedido|meu copo|meu brinde|link.*nao|nao.*(?:copo|brinde|link))\b/)
  end

  def self.topic(text)
    return 'identity' if text.match?(/\A(?:voce|vc) e (?:uma pessoa|humana?|um humano)\z/)
    return 'handoff' if handoff?(text)
    return 'health' if HEALTH.match?(text)

    clean = text.sub(/\A(?:oi+|ola|bom dia|boa tarde|boa noite) /, '').delete_suffix(' por favor')
    SOCIAL.each { |key, pattern| return key if pattern.match?(clean) }
    nil
  end
end
