require 'rails_helper'

RSpec.describe 'NICO knowledge sources', type: :request do
  let(:account) { create(:account, custom_attributes: { 'nico_enabled' => true }) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/jrc_nico/knowledge_documents" }
  let(:headers) { admin.create_new_auth_token }
  let(:sources) { JrcNico::KnowledgeDocument.where(account: account) }
  let(:params) { { title: 'FAQ', body: 'Interno', audience: 'both', source_name: 'FAQ.txt', campaign_answers: 'Pix? => Sim' } }

  def approve(row)
    post "#{path}/#{row.id}/approve", params: { digest: row.digest }, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
  end

  it 'keeps the old text active until approval, isolates audiences and removes all versions' do
    post path, params: params, headers: headers, as: :json
    original = sources.first!
    expect(sources.for_campaigns).to be_empty
    approve(original)
    expect(sources.for_campaigns).to contain_exactly(original)
    post "#{path}/#{original.id}/replace", params: params.merge(audience: 'campaigns'), headers: headers, as: :json
    draft = sources.find_by!(previous_id: original.id)
    expect(sources.approved).to contain_exactly(original)
    approve(draft)
    expect(sources.approved).to be_empty
    expect(sources.for_campaigns).to contain_exactly(draft)
    patch "#{path}/#{draft.id}/toggle", params: { enabled: false }, headers: headers, as: :json
    expect(sources.for_campaigns).to be_empty
    delete "#{path}/#{draft.id}", headers: headers
    expect(sources).to be_empty
  end

  it 'rejects unsafe answers and excludes expired documents' do
    post path, params: params.merge(campaign_answers: 'Pix => https://example.org'), headers: headers, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    post path, params: params.merge(expires_on: 2.days.ago.to_date), headers: headers, as: :json
    approve(sources.first!)
    expect(sources.approved).to be_empty
    expect(sources.for_campaigns).to be_empty
  end

  it 'prevents deletion by agents and cross-account access' do
    doc = sources.create!(params.merge(author: admin))
    agent = create(:user, account: account, role: :agent)
    delete "#{path}/#{doc.id}", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:forbidden)
    other = create(:account, custom_attributes: { 'nico_enabled' => true })
    owner = create(:user, account: other, role: :administrator)
    delete "/api/v1/accounts/#{other.id}/jrc_nico/knowledge_documents/#{doc.id}", headers: owner.create_new_auth_token
    expect(response).to have_http_status(:not_found)
    expect(sources).to exist
  end
end
