require 'rails_helper'

RSpec.describe JrcCampaigns::OfferDeadline do
  let(:campaign) do
    instance_double(JrcCampaigns::Campaign, scheduled_at: Time.utc(2026, 12, 27, 22),
                                            sending_window: { 'timezone' => 'America/Sao_Paulo' })
  end
  let(:values) { Array.new(7) { { text: '21H' } } }
  let(:info) { { name: 'oferta_relmpago_r8', parameters: [{ type: 'body', parameters: values }] } }

  it 'stops at the advertised local end even after a delayed resume' do
    expect(described_class.decision(campaign, info, Time.utc(2026, 12, 27, 23, 59))).to be_nil
    expect(described_class.decision(campaign, info, Time.utc(2026, 12, 28)).first).to eq(:pause)
  end

  it 'requests review of an invalid end without blocking unrelated templates' do
    values.last[:text] = '25:61'
    expect(described_class.decision(campaign, info).first).to eq(:pause)
    expect(described_class.decision(campaign, info.merge(name: 'other'))).to be_nil
  end
end
