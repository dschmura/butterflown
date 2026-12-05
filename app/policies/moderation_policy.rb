# The admins' screens: the moderation queue and the audit log, for a community's admins and its owner. What each
# item shows, and who may act on it, its own policy decides. See /docs/developer/moderation.
class ModerationPolicy < ApplicationPolicy
  def show? = membership&.admin? || false

  alias_method :audit_log?, :show?
end
