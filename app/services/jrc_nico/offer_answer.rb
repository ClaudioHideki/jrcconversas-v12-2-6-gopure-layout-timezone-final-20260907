class JrcNico::OfferAnswer
  TOPICS = %w[price time link benefit].freeze
  ESCALATE = /\b(?:atendente|humano|pessoa|reclamacao|reembolso|pedido|entrega|frete|cupom|
               saude|gravida|tratamento|cura|dose|remedio|nao|erro|problema|falha|quebrado|parar|sair|cancelar)\b/x
  QUESTIONS = {
    'price' => /\A(?:preco|valor|quanto (?:custa|fica|e|ta|sai))(?: ele| ela)?\z/,
    'time' => /\A(?:horario|ate (?:que horas|quando)|(?:quando|que horas?|a que horas) (?:comeca|abre|termina|acaba|inicia|vai ser|e))\z/,
    'link' => /\A(?:(?:me )?(?:envia|manda|pode enviar|pode mandar|quero|cade) (?:o )?link|link|quero comprar|como (?:faco para )?comprar)\z/,
    'benefit' => /\A(?:tem |ganho |vem com |como (?:ganho|ganhar) |vou ganhar )?(?:o |um )?(?:brinde|copo|desconto)(?: termico| tambem)?\z/
  }.freeze

  def initialize(context)
    @context = context
    @offer = context.offer
  end

  def topic
    text = JrcCampaigns::SequenceReply.normalize(context.message.content)
    dialogue = JrcNico::OfferDialogue.topic(text)
    return dialogue if dialogue
    return 'clarify' if text.blank? || text.length > 350 || ESCALATE.match?(text)

    matching_topic(simplify(text)) || 'clarify'
  end

  def matching_topic(text)
    return 'summary' if text.match?(/\A(?:qual a (?:oferta|promocao)|como funciona|quero saber mais|me fale mais|mais informacoes)\z/)
    return 'summary' if text.match?(/\Aquanto custa (?:e )?(?:vou ganhar|ganho|vem com) (?:o |um )?copo(?: tambem)?\z/)

    QUESTIONS.each { |key, pattern| return key if pattern.match?(text) }
    infer_topic
  end

  def render(topic)
    return if topic == 'handoff'

    if topic == 'clarify' && Time.current < instant('end')
      question = JrcCampaigns::SequenceReply.normalize(context.message.content)
      answer = JrcNico::KnowledgeReply.campaign(context.message.account, question, offer.fetch('product'))
      return answer if answer
    end

    JrcNico::OfferDialogue::REPLIES[topic] || commercial_answer(topic) || JrcNico::OfferDialogue::REPLIES.fetch('clarify')
  end

  def commercial_answer(topic)
    product = offer.fetch('product')
    start = instant('start')
    finish = instant('end')
    now = Time.current
    return "A oferta de #{product} terminou em #{finish.strftime('%d/%m às %H:%M')} (Brasília)." if now >= finish

    return "Nesta Oferta Relâmpago temos #{product}. Quer saber o preço ou o horário?" if topic == 'products'

    info = detail(topic, now >= start)
    return if info.blank? || (topic != 'link' && info.match?(%r{https?://}i))

    "#{product} · #{start.strftime('%d/%m')} das #{offer['start']} às #{offer['end']} (Brasília).\n#{info}"
  end

  private

  attr_reader :context, :offer

  def simplify(text)
    product = Regexp.escape(JrcCampaigns::SequenceReply.normalize(offer['product']))
    text = text.sub(/\A(?:oi|ola|bom dia|boa tarde|boa noite) /, '').delete_suffix(' por favor')
    text = text.sub(/\A(?:e o |qual (?:e )?o |me diz o )/, '').sub(/ (?:da oferta|a oferta|a promocao|do produto|o produto)\z/, '')
    text.sub(/ (?:do |o |da |a )?#{product}\b(?: na promocao)?/, '')
  end

  def instant(key)
    JrcCampaigns::SequenceBuilder::ZONE.strptime("#{offer.fetch('date')} #{offer.fetch(key)}", '%Y-%m-%d %H:%M')
  end

  def detail(topic, active)
    case topic
    when 'summary' then [price, context.sequence.settings['benefit']].compact_blank.join("\n")
    when 'price' then price
    when 'benefit' then context.sequence.settings['benefit']
    when 'link' then shopping_link(active)
    when 'time' then active ? 'A oferta está no ar.' : 'A oferta ainda não começou.'
    end
  end

  def shopping_link(active)
    active ? offer['url'] : 'O link de compra estará disponível durante a oferta.'
  end

  def price
    value = offer['price'].to_s.strip
    return unless value.match?(/\A(?:R\$\s*)?\d+(?:[.,]\d{1,2})?\z/)

    "Preço na oferta: R$ #{value.sub(/\AR\$\s*/, '').tr('.', ',')}."
  end

  def infer_topic
    account = context.message.account
    return unless ENV['NICO_MODE'] == 'provider' && account.custom_attributes['nico_customer_delegation_enabled'] == true

    classify(account, context.recipient.campaign.created_by)
  end

  def classify(account, user)
    JrcNico::OperationalAccess.new(account: account, user: user).authorize!.conversation(context.conversation.display_id)
    result = JrcNico::OperationalInference.call(account: account, user: user, kind: 'customer',
                                                message: context.message.content, context: classification_context)
    return if result['mode'] != 'provider' || result['handoff']

    TOPICS.find { |key| result['reply'].to_s.strip == key }
  rescue StandardError => e
    Rails.logger.warn("NICO offer classification failed message=#{context.message.id} error=#{e.class}")
    nil
  end

  def classification_context
    {
      objective: "Classifique apenas perguntas sobre #{offer['product']}. Responda só com price (preço), time (horário), " \
                 'link (comprar), benefit (brinde) ou clarify (outro produto, dúvida ambígua ou outro assunto).',
      company: context.message.account.name, authorized_actions: [], completed_actions: [], conversation: [],
      knowledge: [], products: [], modules: {}, pending_requests: [], continuation: false,
      timezone: 'America/Sao_Paulo', today: Time.current.iso8601
    }
  end
end
