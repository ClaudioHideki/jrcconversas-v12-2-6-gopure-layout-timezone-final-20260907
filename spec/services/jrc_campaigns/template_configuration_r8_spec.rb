require 'rails_helper'

RSpec.describe JrcCampaigns::TemplateConfiguration do
  let(:account) { create(:account) }
  let(:channel) { build_stubbed(:channel_whatsapp, account: account) }
  let(:inbox) { build_stubbed(:inbox, account: account, channel: channel) }
  let(:components) { [{ 'type' => 'BODY', 'text' => 'Olá {{1}}' }] }
  let(:template) { { 'name' => 'approved', 'language' => 'pt_BR', 'status' => 'APPROVED', 'components' => components } }
  let(:params) { { 'processed_params' => { 'body' => { '1' => 'Ana' } } } }
  let(:step) { { 'kind' => 'template', 'template_name' => 'approved', 'template_language' => 'pt_BR', 'template_params' => params } }
  let(:configuration) { described_class.new(inbox: inbox, step: step) }

  before do
    allow(channel).to receive(:message_templates).and_return([template])
    allow(channel).to receive(:inbox).and_return(inbox)
  end

  it 'selects the approved R8 template with its fixed Instagram and opt-out buttons' do
    template['name'] = step['template_name'] = 'oferta_relmpago_r8'
    components.first['text'] = (1..7).map { |i| "{{#{i}}}" }.join(' ')
    params['processed_params']['body'] = (1..7).to_h { |i| [i.to_s, "value #{i}"] }
    buttons = [{ 'type' => 'URL', 'text' => 'Assistir no Instagram.', 'url' => 'https://www.instagram.com/gopure.com.br' },
               { 'type' => 'QUICK_REPLY', 'text' => 'Parar promoções.' }]
    components << { 'type' => 'BUTTONS', 'buttons' => buttons }
    expect(configuration.validate!['components'].last['buttons']).to eq(buttons)
    payload = configuration.payload
    expect(payload[:name]).to eq('oferta_relmpago_r8')
    expect(payload[:parameters].first[:parameters].length).to eq(7)
  end
end
