require 'rails_helper'

RSpec.describe 'Campaign batch upload', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:headers) { admin.create_new_auth_token }
  let(:base) { "/api/v1/accounts/#{account.id}/jrc_campaigns" }
  let(:id) { SecureRandom.uuid }

  before { account.enable_features!('jrc_campaigns') }

  def submit(offset, count)
    entries = Array.new(count) do |index|
      { phone: "+55119#{80_000_000 + offset + index}", excel_variables: { v1: "Test #{index}", v2: '12h', v3: 'Happy Day' } }
    end
    post "#{base}/sanitized_lists", headers: headers, as: :json,
                                    params: { name: 'Test', entries: entries, batch: { id: id, offset: offset, total: 501 } }
  end

  it 'shows a single complete audience and maps variables to the preview' do
    submit(0, 500)
    expect(response).to have_http_status(:accepted)
    expect(account.jrc_campaign_sanitized_lists).to be_empty
    submit(500, 1)
    expect(response).to have_http_status(:created)
    list = account.jrc_campaign_sanitized_lists.sole
    submit(500, 1)
    expect(response.parsed_body['id']).to eq(account.jrc_campaign_sanitized_lists.sole.id)
    post "#{base}/campaigns/audience_preview", headers: headers, as: :json,
                                               params: { campaign: { audience_type: 'sanitized_list', delivery_channel: 'whatsapp',
                                                                     audience_config: { sanitized_list_id: list.id } } }
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['estimated_recipients']).to eq(501)
    expect(response.parsed_body.dig('sample', 0, 'excel_variables', 'v3')).to eq('Happy Day')
  end
end
