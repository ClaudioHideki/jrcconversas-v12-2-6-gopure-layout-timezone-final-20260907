class InboxPolicy < ApplicationPolicy
  class Scope
    attr_reader :user_context, :user, :scope, :account, :account_user

    def initialize(user_context, scope)
      @user_context = user_context
      @user = user_context[:user]
      @account = user_context[:account]
      @account_user = user_context[:account_user]
      @scope = scope
    end

    def resolve
      user.assigned_inboxes
    end
  end

  def index?
    true
  end

  def show?
    # FIXME: for agent bots, lets bring this validation to policies as well in future
    return true if @user.is_a?(AgentBot)

    Current.user.assigned_inboxes.include? record
  end

  def assignable_agents?
    true
  end

  def agent_bot?
    true
  end

  def campaigns?
    @account_user.administrator?
  end

  def create?
    @account_user.administrator?
  end

  def update?
    @account_user.administrator?
  end

  def destroy?
    @account_user.administrator?
  end

  def set_agent_bot?
    @account_user.administrator?
  end

  def avatar?
    @account_user.administrator?
  end

  def sync_templates?
    @account_user.administrator?
  end

  # check_authorization uses Inbox after fetch_inbox has authorized the scoped record.
  def whatsapp_templates?
    return false unless user && account
    return false unless record == Inbox || (record.account_id == account.id && show?)

    user.is_a?(SuperAdmin) || template_member?
  end

  def refresh_whatsapp_templates?
    whatsapp_templates? && (user.is_a?(SuperAdmin) || account_user.administrator?)
  end

  alias update_whatsapp_template_rule? refresh_whatsapp_templates?
  alias whatsapp_template_logs? refresh_whatsapp_templates?

  def health?
    @account_user.administrator?
  end

  def reset_secret?
    @account_user.administrator?
  end

  def enable_whatsapp_calling?
    @account_user.administrator?
  end

  def disable_whatsapp_calling?
    @account_user.administrator?
  end

  def set_inbound_calls?
    @account_user.administrator?
  end

  private

  def template_member?
    account_user.present? && account_user.account_id == account.id && account_user.user_id == user.id
  end
end
