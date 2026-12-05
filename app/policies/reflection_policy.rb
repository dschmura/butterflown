# Who may reflect on a memory: add their own written reflection to it. See /docs/developer/memories.
class ReflectionPolicy < ApplicationPolicy
  def create?
    return false unless user && record.contributor_id == user.id && in_the_memorys_community?
    return false if memory.author_id == user.id
    return false if memory.reflect_rule == "author"
    return false unless memory.workspace.accepts_new_memories?

    membership&.may_reflect? && Memory.visible_to(user).exists?(memory.id)
  end

  # Its writer alone, from inside the community, while it takes changes and they still see the original.
  def update?
    writes_it? && memory.workspace.accepts_new_memories? && Memory.visible_to(user).exists?(memory.id)
  end

  # Its writer alone; moderation holding it doesn't stop them, as deleting settles it.
  def destroy?
    writes_it? && memory.workspace.accepts_new_memories?
  end

  # The writer keeping their reflection as their own memory, once its original was deleted or withdrawn;
  # keepable_by? holds the rest, preset and an open community included, so no caller can skip them.
  def keep_as_memory?
    in_the_memorys_community? && record.keepable_by?(user)
  end

  # From their exit page, for 90 days after they went, as their memories are; never once removed for cause.
  def delete_from_exit_page?
    user.present? && record.persisted? && record.reflection? &&
      MemoryResource.on_exit_page_of(user).exists?(record.id) &&
      !memory.workspace.memberships.exists?(user_id: user.id, departure: "removed_for_cause")
  end

  private

  def memory = record.memory

  def writes_it? = user.present? && record.persisted? && record.reflection? && record.contributor_id == user.id &&
    in_the_memorys_community? && membership.present?

  # A resource carries no workspace_id, so ApplicationPolicy's cross-workspace guard can't see it.
  def in_the_memorys_community? = memory.present? && memory.workspace_id == Current.workspace&.id
end
