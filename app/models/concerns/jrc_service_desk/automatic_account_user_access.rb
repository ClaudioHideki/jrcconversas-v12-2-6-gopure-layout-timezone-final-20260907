# frozen_string_literal: true

module JrcServiceDesk::AutomaticAccountUserAccess
  extend ActiveSupport::Concern

  included do
    after_create_commit :enqueue_service_desk_automatic_access
  end

  private

  def enqueue_service_desk_automatic_access
    JrcServiceDesk::AutomaticMembershipJob.enqueue_for(self)
  end
end
