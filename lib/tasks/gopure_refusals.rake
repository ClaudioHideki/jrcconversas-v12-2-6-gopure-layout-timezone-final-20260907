namespace :jrc_campaigns do
  desc 'Simula recusas por conta. Para aplicar, repita com APPLY_DIGEST igual ao digest revisado.'
  task reconcile_refusals: :environment do
    audit = JrcCampaigns::RefusalAudit.new(Account.find(ENV.fetch('ACCOUNT_ID')))
    digest = ENV['APPLY_DIGEST'].presence
    puts JSON.pretty_generate(digest ? audit.apply!(digest) : audit.preview)
  end
end
