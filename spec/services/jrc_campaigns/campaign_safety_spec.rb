require 'rails_helper'

RSpec.describe JrcCampaigns::ApprovalService do
  let(:service) { described_class.new(nil) }
  let(:header) { { 'type' => 'HEADER', 'format' => 'IMAGE', 'example' => { 'header_handle' => ['original'] } } }
  let(:original) { { 'components' => [header, { 'type' => 'BODY', 'text' => 'Original' }] } }

  it 'ignores only refreshed image examples and preserves the signed data' do
    before = original.to_json
    changed = original.deep_dup
    3.times do |i|
      changed['components'][0]['example']['header_handle'] = [i.to_s]
      expect(service.send(:same_definition?, original, changed)).to be(true)
    end
    expect(original.to_json).to eq(before)
    changed['components'][1]['text'] = 'Changed'
    expect(service.send(:same_definition?, original, changed)).to be(false)
  end

  it 'keeps other media, buttons and their destinations significant' do
    header['format'] = 'VIDEO'
    changed = original.deep_dup
    changed['components'][0]['example']['header_handle'] = ['replacement']
    expect(service.send(:same_definition?, original, changed)).to be(false)
    expect(service.send(:same_definition?, original, original.merge('buttons' => [{ 'url' => 'https://example.org' }]))).to be(false)
  end

  it 'distinguishes marketing restrictions, opt-outs and delivery failures' do
    categories = %w[131049 131050 131026 130472].map { |code| JrcCampaigns::FailureReason.category(code, '') }
    expect(categories).to eq(%w[marketing opt_out undeliverable experiment])
  end
end
