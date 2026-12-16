# frozen_string_literal: true

# Shared locked native structural authority. Technical staff never become client actors.
class JrcServiceDesk::StructureAuthority
  def initialize(native_context)
    @native_context = native_context
  end

  def with_lock(resource)
    JrcServiceDesk::Base.transaction do
      lock_identity(fresh_context!)
      context = fresh_context!
      raise Pundit::NotAuthorizedError unless context.allowed?(resource)

      yield context
    end
  end

  private

  def lock_identity(context)
    Account.where(id: context.account.id).lock.take!
    User.where(id: context.user.id).lock('FOR SHARE').take!
    member = AccountUser.where(id: context.account_user.id, account_id: context.account.id,
                               user_id: context.user.id).lock('FOR SHARE').take!
    lock_custom_role(context, member)
  end

  def lock_custom_role(context, member)
    return unless member.respond_to?(:custom_role_id) && member.custom_role_id.present?

    raise Pundit::NotAuthorizedError unless member.custom_role

    member.custom_role.class.where(id: member.custom_role_id, account_id: context.account.id).lock('FOR SHARE').take!
  end

  def fresh_context!
    context = JrcServiceDesk::StructureContext.new(@native_context)
    raise Pundit::NotAuthorizedError unless context.available?

    context
  end
end
