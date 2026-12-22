require 'rails_helper'

RSpec.describe InboxPolicy do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:super_admin) { create(:super_admin) }

  it 'covers every action checked through check_authorization' do
    # These two use explicit callbacks in WhatsappHealthManagement.
    actions = Rails.application.routes.routes.filter_map do |route|
      route.defaults[:action] if route.defaults[:controller] == 'api/v1/accounts/inboxes'
    end.uniq - %w[register_webhook health]
    expect(actions).to include('whatsapp_templates', 'refresh_whatsapp_templates', 'update_whatsapp_template_rule', 'whatsapp_template_logs')
    expect(actions.reject { |action| described_class.public_method_defined?("#{action}?") }).to be_empty
  end

  %i[whatsapp_templates? refresh_whatsapp_templates? update_whatsapp_template_rule? whatsapp_template_logs?].each do |permission|
    it "applies the account and role boundary for #{permission}" do
      membership = account.account_users.find_by!(user: agent)
      administrator = account.account_users.find_by!(user: admin)
      expect(described_class.new({ account: account, user: agent, account_user: membership }, Inbox).public_send(permission))
        .to eq(permission == :whatsapp_templates?)
      expect(described_class.new({ account: account, user: admin, account_user: administrator }, Inbox).public_send(permission)).to be(true)
      expect(described_class.new({ account: account, user: super_admin }, Inbox).public_send(permission)).to be(true)
      expect(described_class.new({ account: account, user: agent, account_user: administrator }, Inbox).public_send(permission)).to be_falsey
      expect(described_class.new({ account: create(:account), user: admin, account_user: administrator }, Inbox).public_send(permission)).to be_falsey
      expect(described_class.new({ account: account, user: agent }, Inbox).public_send(permission)).to be_falsey
    end
  end
end
