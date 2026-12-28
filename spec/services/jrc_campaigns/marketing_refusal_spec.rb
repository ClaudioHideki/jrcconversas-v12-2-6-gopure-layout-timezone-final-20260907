require 'rails_helper'

RSpec.describe JrcCampaigns::MarketingRefusal do
  let(:account) { create(:account) }
  let(:phone) { '+5511987654321' }
  let(:short) { '+551187654321' }

  it 'handles repeated refusals and aliases within the owning account only' do
    [phone, short, phone].each { |value| described_class.record(account, value) }
    expect(account.jrc_campaign_blacklists.count).to eq(1)
    expect(JrcCampaigns::EligibilityPolicy.new(account: account, phone_number: short).rejection_reason).to be_present
    expect(JrcCampaigns::EligibilityPolicy.new(account: create(:account), phone_number: short).rejection_reason).to be_nil
  end

  it 'recognizes secondary and textual refusals without converting temporary limitations' do
    expect(described_class.error([{ code: 131_049 }, { code: 131_050 }])).to be_present
    expect(described_class.error(message: 'User has chosen to stop receiving marketing messages')).to be_present
    expect(described_class.error(code: 131_049, title: 'healthy ecosystem')).to be_nil
    expect(JrcCampaigns::FailureReason.category(nil, 'Arquivo indisponível no armazenamento.')).to eq('media')
  end

  it 'limits preference changes to explicit marketing stops and a matching identity' do
    preferences = [{ category: 'marketing', value: 'stop', user_id: 'test' }]
    value = { user_preferences: preferences, contacts: [{ user_id: 'test', wa_id: phone }] }
    2.times { described_class.preferences(account, value) }
    preferences.first[:value] = 'resume'
    described_class.preferences(account, value)
    expect(account.jrc_campaign_blacklists.sole.phone_number).to eq(phone)
    expect(described_class.explicit?(nil, '131050: cancelled')).to be(true)
  end

  it 'requires newer verified evidence before lifting a marketing stop' do
    entry = described_class.record(account, phone)
    admin = create(:user, account: account, role: :administrator)
    expect { described_class.reauthorize!(entry, admin, -1) }.to raise_error(ActiveRecord::RecordNotFound)
    expect(account.jrc_campaign_blacklists.count).to eq(1)
  end

  it 'accepts an explicit later WhatsApp grant from the same sender only' do
    user = create(:user, account: account, role: :administrator)
    inbox = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    contact = create(:contact, account: account, phone_number: phone)
    link = create(:contact_inbox, inbox: inbox, contact: contact, source_id: phone.delete_prefix('+'))
    conversation = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: link)
    entry = described_class.record(account, phone)
    travel 1.minute
    message = create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, message_type: :incoming,
                               source_id: 'wamid.test.grant', content: 'Autorizo receber promoções novamente pelo WhatsApp')
    described_class.reauthorize!(entry, user, message.id)
    expect(account.jrc_campaign_blacklists).to be_empty
    expect(JrcCampaigns::Consent.active.where(account: account).sole.evidence).to include(message.id.to_s)
  end

  it 'detects loss of the test blob even after successful validation' do
    file = { io: File.open(Rails.root.join('spec/assets/avatar.png')), filename: 'avatar.png', content_type: 'image/png' }
    asset = account.jrc_campaign_media_assets.create!(kind: 'image', file: file)
    expect(JrcCampaigns::MediaGuard.fetch!(account, asset.id)).to eq(asset)
    blob = asset.file.blob
    raise unless Rails.env.test? && blob.service.is_a?(ActiveStorage::Service::DiskService)

    blob.service.delete(blob.key)
    expect { JrcCampaigns::MediaGuard.fetch!(account, asset.id) }.to raise_error(JrcCampaigns::MediaGuard::Unavailable, /armazenamento/)
  end

  it 'rejects imported consent after a withdrawal' do
    described_class.record(account, phone)
    csv = "phone_number,source,granted_at,evidence\n#{short},site,2020-01-01T10:00:00Z,source"
    importer = JrcCampaigns::ConsentImporter.new(account: account, user: create(:user), csv: csv)
    expect { importer.import! }.to raise_error(ArgumentError)
    expect(account.jrc_campaign_blacklists.count).to eq(1)
  end
end
