# frozen_string_literal: true

module JrcServiceDesk::AutomaticConfirmedUserAccess
  extend ActiveSupport::Concern

  included do
    after_update_commit :enqueue_confirmed_service_desk_access, if: :saved_change_to_confirmed_at?
  end

  private

  def enqueue_confirmed_service_desk_access
    return unless confirmed_at

    account_users.find_each { |member| JrcServiceDesk::AutomaticMembershipJob.enqueue_for(member) }
  end
end
