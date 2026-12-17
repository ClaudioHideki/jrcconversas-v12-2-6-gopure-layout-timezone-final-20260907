# frozen_string_literal: true

class JrcServiceDesk::AutomaticMembershipJob < ApplicationJob
  queue_as :default

  def self.enqueue_for(member)
    account = Account.find(member.account_id)
    return unless account.feature_enabled?('jrc_service_desk') && account.internal_attributes[JrcServiceDesk::AutomaticAccessPolicyService::KEY]

    perform_later(member.id)
  end

  def perform(account_user_id)
    JrcServiceDesk::AutomaticMembershipService.new.call(account_user_id)
  end
end
