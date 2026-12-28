# frozen_string_literal: true

raise unless ENV.fetch('GOPURE_FIXTURE') == 'offline'
raise unless %w[gopure_image_smoke campaign_recovery_gopure_test].include?(ActiveRecord::Base.connection.current_database)

def operator_for(account, role)
  user = User.new(email: "#{role}@qa.example.test", name: "QA #{role}", password: ENV.fetch('QA_PASSWORD'))
  user.skip_confirmation!
  user.save!
  AccountUser.create!(user: user, account: account, role: role)
end

account = Account.create!(name: 'QA workspace', locale: 'pt_BR')
account.enable_features!('jrc_campaigns')
other = Account.create!(name: 'Separate QA', locale: 'pt_BR')
other.enable_features!('jrc_campaigns')
operator_for(account, :administrator)
operator_for(account, :agent)

channel = Channel::Whatsapp.new(account: account, provider: 'whatsapp_cloud', phone_number: '+12025550123',
                                provider_config: { 'phone_number_id' => '80801', 'api_key' => 'synthetic',
                                                   'business_account_id' => '6601', 'source' => 'embedded_signup' })

def channel.sync_templates; end

def channel.validate_provider_config; end

channel.message_templates = [QaGraph.template]
channel.save!
Inbox.create!(name: 'WhatsApp QA 0801', channel: channel, account: account)
Redis::Alfred.delete(::Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
puts "QA_IDS=#{account.id},#{other.id}"
