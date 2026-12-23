class JrcCampaigns::SequenceImportJob < ApplicationJob
  queue_as :default

  def perform(account_id, user_id, id)
    upload = JrcCampaigns::SequenceImport.new(account_id, user_id, id)
    status = upload.status
    return if status['sequence_id'] || status['error']

    prepare(upload, account_id, user_id)
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    upload&.progress(0, error: e.message)
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordNotFound
    upload.progress(0, error: 'Confira o nome da sequência, a caixa e a lista.')
  end

  private

  def prepare(upload, account_id, user_id)
    account = Account.find(account_id)
    member = account.account_users.find_by!(user_id: user_id)
    raise ArgumentError, 'Acesso não autorizado.' unless member.administrator? && account.feature_enabled?('jrc_campaigns')

    sequence = JrcCampaigns::Sequence.new(upload.attributes.merge(account: account))
    ApplicationRecord.uncached do
      JrcCampaigns::SequenceBuilder.new(sequence, member.user).save! { |count| upload.progress(count) }
    end
    upload.progress(sequence.offers.length, sequence_id: sequence.id)
  end
end
