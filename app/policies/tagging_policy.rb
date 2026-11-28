# Who may put a tag on a memory or resource: the same rule as mentioning, the memory's tag rule.
class TaggingPolicy < ApplicationPolicy
  def create?
    return false unless user && record.added_by_id == user.id && in_the_memorys_community?
    return false unless membership&.may_tag? && visible?
    return false if memory.tag_rule == "author" && !authored?

    true
  end

  # From inside the memory's community, by a current member, like adding one.
  def destroy?
    user.present? && in_the_memorys_community? && membership.present? && (record.added_by_id == user.id || authored?)
  end

  private

  def memory = record.memory

  def visible?
    record.taggable.class.visible_to(user).exists?(record.taggable_id)
  end

  def authored? = memory&.author_id == user&.id

  # A tagging carries no workspace_id, so ApplicationPolicy's cross-workspace guard can't see it.
  def in_the_memorys_community? = memory.present? && memory.workspace_id == Current.workspace&.id
end
