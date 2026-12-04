# Who may open a community's people and each person's page: its members. A guest finds what was opened to them
# through the feed. See /docs/developer/people.
class PersonPolicy < ApplicationPolicy
  def index? = membership.present? && !membership.guest?

  def show? = index?
end
