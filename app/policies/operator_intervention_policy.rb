# Only an operator steps into a community's roles. See /docs/developer/moderation.
class OperatorInterventionPolicy < ApplicationPolicy
  def create?
    user.present? && user.operator?
  end
end
