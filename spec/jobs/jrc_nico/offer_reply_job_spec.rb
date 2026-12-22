require 'rails_helper'

RSpec.describe JrcNico::OfferReplyJob, type: :request do
  let(:account) { create(:account, custom_attributes: { 'nico_enabled' => true }) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
  end
  let(:phone) { '+5511999990001' }
  let(:contact) { create(:contact, account: account, phone_number: phone) }
  let(:link) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: phone.delete_prefix('+')) }
  let(:chat) { create(:conversation, account: account, contact: contact, contact_inbox: link, inbox: inbox, status: :open) }
  let(:list) { account.jrc_campaign_sanitized_lists.create!(name: 'teste') }
  let(:offer) do
    { 'date' => Date.tomorrow.iso8601, 'start' => '20:00', 'end' => '21:00',
      'product' => 'Teste', 'price' => 'R$ 52,25', 'url' => 'https://example.org/teste?x=1' }
  end
  let(:sequence) do
    JrcCampaigns::Sequence.create!(account: account, inbox: inbox, list: list, name: 'teste',
                                   settings: { 'nico' => true, 'benefit' => 'Um copo por pedido.' }, offers: [offer])
  end
  let(:campaign) do
    account.jrc_campaigns.create!(name: 'teste', created_by: admin, inbox: inbox, delivery_channel: 'whatsapp',
                                  metadata: { 'sequence_id' => sequence.id, 'offer_index' => 0, 'phase' => 'invite',
                                              'expires_at' => 2.days.from_now.iso8601 })
  end
  let(:recipient) do
    run = campaign.executions.create!(run_number: 1, status: 'running', started_at: Time.current)
    run.recipients.create!(campaign: campaign, inbox: inbox, phone_number: phone, destination: phone, status: 'sent', sent_at: Time.current)
  end
  let(:outgoing) { chat.messages.outgoing.where(private: false) }

  before do
    account.enable_features('jrc_campaigns')
    account.save!
    step = campaign.steps.create!(kind: 'template', position: 0, template_name: 'invite', template_language: 'pt_BR')
    recipient.deliveries.create!(step: step, inbox: inbox, status: 'sent', sent_at: Time.current, external_id: 'wamid.test')
  end

  def ask(text, reference = 'wamid.test', from: phone)
    message = chat.messages.create!(account: account, inbox: inbox, sender: contact, content: text, message_type: :incoming)
    payload = { from: from, type: 'text', context: { id: reference }, text: { body: text } }
    perform_enqueued_jobs(only: described_class) { JrcCampaigns::SequenceReply.new(message, payload).perform }
    message
  end

  it 'only accepts an authenticated campaign reply and deduplicates retries' do
    ask('Qual o preço?', nil)
    ask('Qual o preço?', 'unknown')
    ask('Qual o preço?', from: '+5511999990002')
    expect(outgoing.count).to eq(0)
    message = ask('Qual o preço?')
    described_class.perform_now(message.id, recipient.id, message.created_at.to_i, chat.assignee_id)
    expect(outgoing.pluck(:content)).to contain_exactly(include('R$ 52,25'))
  end

  it 'continues only for two hours and never shares a link early' do
    ask('Me manda o link')
    expect(outgoing.last.content).not_to include('https')
    ask('Tem copo?', nil)
    expect(outgoing.last.content).to include('Um copo')
    travel 121.minutes do
      ask('Quanto custa?', nil)
      expect(outgoing.count).to eq(2)
    end
  end

  it 'uses the Brasilia window and withholds the link at closing' do
    start = JrcCampaigns::SequenceBuilder::ZONE.parse("#{offer['date']} 20:00")
    travel_to(start) { ask('Quero comprar') }
    expect(outgoing.last.content).to include(offer['url'])
    travel_to(start + 1.hour) { ask('Quero comprar') }
    expect(outgoing.last.content).to include('terminou')
  end

  it 'preserves the opt-out and does not answer blocked recipients' do
    ask('Parar promoções.')
    ask('Quanto custa?')
    expect(outgoing.pluck(:content)).to contain_exactly(include('saiu'))
  end

  it 'leaves human conversations alone' do
    chat.messages.create!(account: account, inbox: inbox, sender: admin, content: 'Atendimento', message_type: :outgoing)
    ask('Quanto custa?')
    expect(outgoing.count).to eq(1)
  end

  it 'leaves a private note for a human instead of improvising' do
    ask('O link não abre')
    expect(chat.messages.where(private: true).last.content).to include('atendimento humano')
    expect(outgoing.last.content).to include('equipe')
    ask('Quanto custa?')
    expect(outgoing.count).to eq(1)
  end

  it 'ignores a reply to a different message even within a follow-up window' do
    ask('Que horas começa?')
    ask('Me manda o link', 'wamid.unrelated')
    expect(outgoing.count).to eq(1)
  end

  it 'rechecks the blacklist before the queued reply' do
    message = chat.messages.create!(account: account, inbox: inbox, sender: contact, content: 'Qual o preço?', message_type: :incoming)
    account.jrc_campaign_blacklists.create!(phone_number: phone, source: 'sequence', reason: 'Parar promoções')
    described_class.perform_now(message.id, recipient.id, message.created_at.to_i, chat.assignee_id)
    expect(outgoing).to be_empty
  end

  it 'processes an actual cloud webhook with the right offer and no external requests' do
    chat
    item = { from: link.source_id, type: 'text', id: "wamid.#{SecureRandom.hex}", context: { id: 'wamid.test' },
             text: { body: 'Quanto custa o Teste na promoção? Vou ganhar o copo também?' } }
    value = { contacts: [{ wa_id: link.source_id, profile: { name: 'Teste' } }], messages: [item] }
    webhook = { entry: [{ changes: [{ value: value }] }] }.with_indifferent_access
    perform_enqueued_jobs(only: described_class) do
      Whatsapp::IncomingMessageWhatsappCloudService.new(inbox: inbox, params: webhook).perform
    end
    expect(outgoing.pluck(:content)).to contain_exactly(include('R$ 52,25', 'Um copo'))
  end

  it 'keeps interest confirmation separate and allows the next unquoted question' do
    campaign.dup.tap do |opening|
      opening.metadata = campaign.metadata.merge('phase' => 'open')
      opening.scheduled_at = 1.day.from_now
      opening.save!
    end
    ask('Quero ser avisado.')
    expect(outgoing.pluck(:content)).to contain_exactly(include('Interesse registrado'))
    ask('Que horas começa?', nil)
    expect(outgoing.last.content).to include('20:00')
  end

  it 'uses the provider only for classification and ignores generated URLs' do
    account.update!(custom_attributes: account.custom_attributes.merge('nico_customer_delegation_enabled' => true))
    allow(JrcNico::OperationalInference).to receive(:call).and_return(
      { 'mode' => 'provider', 'reply' => 'price' }, { 'mode' => 'provider', 'reply' => 'https://example.invalid' }
    )
    with_modified_env(NICO_MODE: 'provider') do
      ask('Qual a quantia que preciso pagar?')
      expect(outgoing.last.content).to include('52,25')
      ask('Pode me dar outro endereço?')
      expect(outgoing.last.content).to include('Pode me contar')
    end
  end

  it 'keeps simple questions in the campaign without handing off' do
    ask('Oi, tudo bem?')
    ask('Quem é vc?', nil)
    ask('Quais produtos temos?', nil)
    ask('E a cor?', nil)
    ask('Quanto custa?', nil)
    ask('Obrigado!', nil)
    expected = [
      include('Oi!'), include('NICO'), include('Teste'), include('Pode me contar'), include('52,25'), include('agradeço')
    ]
    expect(outgoing.reorder(id: :asc).pluck(:content)).to match(expected)
    expect(chat.messages.where(private: true)).to be_empty
  end

  it 'does not promise health outcomes' do
    ask('Isso cura?')
    expect(outgoing.last.content).to include('profissional de saúde')
  end

  ['Quero falar com um atendente', 'Não veio meu copo'].each do |request|
    it "respects an explicit escalation for #{request}" do
      ask(request)
      ask('Quanto custa?')
      expect(outgoing.pluck(:content)).to contain_exactly(include('equipe'))
    end
  end

  it 'lets only an administrator enable or disable assistance' do
    path = "/api/v1/accounts/#{account.id}/jrc_campaigns/sequences/#{sequence.id}/nico"
    agent = create(:user, account: account, role: :agent)
    patch path, params: { enabled: false }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    patch path, params: { enabled: false }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    ask('Quanto custa?')
    expect(outgoing).to be_empty
  end

  context 'with a confirmed interest in another conversation' do
    let(:finish) { JrcCampaigns::SequenceBuilder::ZONE.parse("#{offer['date']} 21:00") }

    before do
      account.jrc_campaigns.create!(name: 'open', created_by: admin, inbox: inbox, delivery_channel: 'whatsapp',
                                    scheduled_at: finish - 1.hour,
                                    metadata: { 'sequence_id' => sequence.id, 'offer_index' => 0, 'phase' => 'open' })
      old = create(:conversation, account: account, contact: contact, contact_inbox: link, inbox: inbox)
      click = old.messages.create!(account: account, inbox: inbox, sender: contact, content: 'Quero ser avisado', message_type: :incoming)
      sequence.responses.create!(account: account, offer_index: 0, campaign_id: campaign.id, phone: phone, message_id: click.id, kind: 'interest')
      old.update!(status: :resolved)
    end

    def legacy_handoff(question)
      source = chat.messages.create!(account: account, inbox: inbox, sender: contact, content: question, message_type: :incoming)
      chat.messages.create!(account: account, inbox: inbox, message_type: :outgoing, content: 'Equipe',
                            additional_attributes: { offer_handoff: true, nico_offer_reply_to: source.id, sequence_id: sequence.id })
    end

    it 'resumes after an old unnecessary handoff on a new question' do
      legacy_handoff('Quem é você?')
      ask('Quais produtos vocês têm?', nil)
      expect(outgoing.last.content).to include('Teste')
    end

    it 'respects human intervention even after an unnecessary handoff' do
      legacy_handoff('Quem é você?')
      chat.messages.create!(account: account, inbox: inbox, sender: admin, content: 'Olá', message_type: :outgoing)
      expect { ask('Quanto custa?', nil) }.not_to change(outgoing, :count)
    end

    it 'keeps a previous explicit request for an agent' do
      legacy_handoff('Quero falar com uma pessoa')
      expect { ask('Quanto custa?', nil) }.not_to change(outgoing, :count)
    end

    it 'answers beyond two hours until closing and never extends the offer' do
      travel_to(finish - 2.hours) do
        ask('Qual o valor do produto?', nil)
        expect(outgoing.last.content).to include('52,25')
      end
      travel_to(finish - 5.minutes) { ask('Me manda o link', nil) }
      expect(outgoing.last.content).to include(offer['url'])
      travel_to(finish) { ask('Qual o valor do produto?', nil) }
      expect(outgoing.count).to eq(2)
    end

    it 'does not override an unrelated reference or a refusal' do
      ask('Qual o preço?', 'other')
      ask('Parar promoções', 'wamid.test')
      expect { ask('Qual o preço?', nil) }.not_to change(outgoing, :count)
      expect(outgoing.count).to eq(1)
    end

    it 'ignores ambiguous interests' do
      interest = sequence.responses.first
      second = sequence.dup
      second.update!(name: 'outra')
      invite = campaign.dup
      invite.update!(name: 'convite 2', metadata: campaign.metadata.merge('sequence_id' => second.id))
      run = invite.executions.create!(run_number: 1, status: 'running', started_at: Time.current)
      run.recipients.create!(campaign: invite, inbox: inbox, phone_number: phone, destination: phone, status: 'sent', sent_at: Time.current)
      campaign.dup.update!(name: 'abertura 2', metadata: invite.metadata.merge('phase' => 'open'))
      click = chat.messages.create!(account: account, inbox: inbox, sender: contact, content: 'Quero ser avisado', message_type: :incoming)
      interest.dup.update!(sequence: second, campaign_id: invite.id, message_id: click.id)
      ask('Qual o preço?', nil)
      expect(outgoing).to be_empty
    end

    it 'rechecks expiration when processing a queued question' do
      travel_to(finish - 1.minute)
      msg = chat.messages.create!(account: account, inbox: inbox, sender: contact, content: 'Quanto custa?', message_type: :incoming)
      travel_to(finish)
      described_class.perform_now(msg.id, recipient.id, nil, chat.assignee_id)
      expect(outgoing).to be_empty
    end
  end

  it 'matches conversational shipping questions only for this product and ignores unrelated public entries' do
    JrcNico::KnowledgeDocument.create!(account: account, author: admin, approved_by: admin, approved_at: Time.current,
                                       audience: 'both', title: 'Manual', body: 'Somente interno',
                                       campaign_answers: "Tem frete grátis? => Segundo o manual, acima de R$ 99.\nComo usar CRM? => Abrir menu")
    ask('Oi, gostaria de saber se tem frete grátis para o Teste, por favor?')
    expect(outgoing.reorder(:id).last.content).to eq('Acima de R$ 99.')
    ask('Tem frete grátis para o Outro?')
    expect(outgoing.reorder(:id).last.content).not_to include('R$ 99')
    ask('Como usar CRM?')
    expect(outgoing.reorder(:id).last.content).not_to match(/Abrir menu|Somente interno/)
  end

  it 'uses only approved public answers on eligible campaign questions and respects handoff' do
    doc = JrcNico::KnowledgeDocument.create!(account: account, author: admin, approved_by: admin, approved_at: Time.current,
                                             audience: 'campaigns', title: 'Manual', body: 'Não expor',
                                             campaign_answers: "Tem frete grátis? => Consulte a região.\nQuero um atendente => Não enviar")
    ask('Tem frete grátis?')
    expect(outgoing.reorder(:id).last.content).to eq('Consulte a região.')
    doc.update!(disabled_at: Time.current)
    ask('Tem frete grátis?')
    expect(outgoing.reorder(:id).last.content).not_to eq('Consulte a região.')
    doc.update!(disabled_at: nil)
    ask('Quero um atendente')
    expect(outgoing.reorder(:id).last.content).to include('equipe')
  end
end
