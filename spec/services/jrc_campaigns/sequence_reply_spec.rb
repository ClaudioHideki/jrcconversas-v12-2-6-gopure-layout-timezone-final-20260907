require 'rails_helper'

RSpec.describe JrcCampaigns::SequenceReply do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:provider) { 'whatsapp_cloud' }
  let(:inbox) do
    create(:channel_whatsapp, account: account, provider: provider, sync_templates: false, validate_provider_config: false).inbox
  end
  let(:contacts) { Array.new(3) { |index| create(:contact, account: account, phone_number: "+551199999000#{index}") } }
  let(:campaign) do
    account.jrc_campaigns.create!(name: 'Synthetic cloud schedule', created_by: admin, inbox: inbox,
                                  delay_min_seconds: 60, delay_max_seconds: 60,
                                  audience_config: { recipient_selection_mode: 'include', recipient_selection_keys: contacts.first(2).map do |contact|
                                    "contact:#{contact.id}"
                                  end },
                                  sending_window: { start: '00:00', end: '23:59', days: (0..6).to_a, timezone: 'UTC' })
  end

  around { |example| travel_to(Time.utc(2026, 11, 26, 15)) { example.run } }

  before do
    inbox.channel.update!(message_templates: [{ 'name' => 'approved', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => [] }])
    campaign.steps.create!(kind: 'template', position: 0, template_name: 'approved', template_language: 'pt_BR')
    campaign.request_review!
    campaign.approve!(admin, campaign.review_digest)
  end

  def stop_message(contact, from, payload = nil)
    link = create(:contact_inbox, contact: contact, inbox: inbox, source_id: contact.phone_number.delete_prefix('+'))
    chat = create(:conversation, account: account, contact: contact, contact_inbox: link, inbox: inbox)
    message = chat.messages.create!(account: account, inbox: inbox, sender: contact, content: 'Parar promoções', message_type: :incoming)
    payload ||= { from: from, type: 'button', context: { id: 'wamid.stop' }, button: { text: 'Parar promoções.' } }
    described_class.new(message, payload)
  end

  def sent_recipient
    account.enable_features('jrc_campaigns')
    account.save!
    recipient = JrcCampaigns::LaunchService.new(campaign).perform.recipients.find_by!(contact: contacts.first)
    recipient.update!(sent_at: Time.current, status: 'sent')
    recipient.deliveries.create!(step: campaign.steps.first, inbox: inbox, status: 'sent', sent_at: Time.current, external_id: 'wamid.stop')
    recipient
  end

  it 'blocks an individual campaign button once without NICO, including a previously approved queued send' do
    recipient = sent_recipient
    future = campaign.dup
    future.update!(name: 'Upcoming', status: 'draft')
    future.steps.create!(kind: 'template', position: 0, template_name: 'approved', template_language: 'pt_BR')
    future.request_review!
    future.approve!(admin, future.review_digest)
    queued = JrcCampaigns::LaunchService.new(future).perform.recipients.find_by!(contact: contacts.first)
    reply = stop_message(contacts.first, recipient.phone_number)
    2.times { reply.perform }
    expect(account.jrc_campaign_blacklists.pluck(:phone_number)).to eq([recipient.phone_number])
    expect(recipient.reload.conversation.messages.outgoing.count).to eq(1)
    expect(JrcCampaigns::AudienceResolver.new(future).entries.map(&:phone_number)).not_to include(recipient.phone_number)
    JrcCampaigns::DispatchStepService.new(recipient: queued, step: future.steps.first).perform
    expect(queued.reload.status).to eq('skipped')
    expect(WebMock).not_to have_requested(:post, /graph.facebook.com/)
  end

  it 'honors a referenced individual test without a campaign recipient and filters the alternate Brazilian number' do
    account.enable_features('jrc_campaigns')
    account.save!
    phone = contacts.first.phone_number
    JrcCampaigns::TestDelivery.create!(account: account, inbox: inbox, requested_by: admin, idempotency_key: SecureRandom.uuid,
                                       phone_number: phone, payload_digest: 'test', external_id: 'wamid.stop', status: 'delivered')
    stop_message(contacts.first, phone).perform
    alternate = JrcCampaigns::Response.phone_forms(phone).first
    expect(JrcCampaigns::EligibilityPolicy.new(account: account, phone_number: alternate).rejection_reason).to include('blacklist')
    expect(JrcCampaigns::EligibilityPolicy.new(account: create(:account), phone_number: phone).rejection_reason).to be_nil
  end

  it 'ignores a mismatched sender despite a valid campaign reference' do
    sent_recipient
    stop_message(contacts.first, contacts.last.phone_number).perform
    expect(account.jrc_campaign_blacklists).to be_empty
  end

  it 'retains sequence reporting for interactive replies without a reference' do
    recipient = sent_recipient
    list = account.jrc_campaign_sanitized_lists.create!(name: 'Test')
    sequence = JrcCampaigns::Sequence.create!(account: account, inbox: inbox, list: list, name: 'Promo', offers: [{ 'product' => 'Test' }])
    campaign.update!(metadata: { sequence_id: sequence.id, offer_index: 0, phase: 'open', expires_at: 1.hour.from_now.iso8601 })
    payload = { from: recipient.phone_number, type: 'interactive', interactive: { button_reply: { title: 'Parar promoções' } } }
    stop_message(contacts.first, recipient.phone_number, payload).perform
    expect(sequence.responses.where(kind: 'stop').pluck(:phone)).to eq([recipient.phone_number])
    expect(account.jrc_campaign_blacklists.pluck(:source)).to eq(['sequence'])
  end
end
