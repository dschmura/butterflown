# Who may reflect on a memory: add their own written reflection to it. See /docs/developer/memories.
class ReflectionPolicy < ApplicationPolicy
  def create?
    return false unless user && record.contributor_id == user.id && in_the_memorys_community?
    return false if memory.author_id == user.id
    return false if memory.reflect_rule == "author"

    membership&.may_reflect? && Memory.visible_to(user).exists?(memory.id)
  end

  # The writer keeping their reflection as their own memory, once its original was deleted or withdrawn.
  def keep_as_memory?
    in_the_memorys_community? && membership&.may_post_memories? && memory.workspace.accepts_new_memories? && record.keepable_by?(user)
  end

  private

  def memory = record.memory

  # A resource carries no workspace_id, so ApplicationPolicy's cross-workspace guard can't see it.
  def in_the_memorys_community? = memory.present? && memory.workspace_id == Current.workspace&.id
end
