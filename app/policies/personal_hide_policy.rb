# "Hide for me": a member taking something they see out of their own sight, or bringing it back. Never their
# own memory or their own part. See /docs/developer/moderation.
class PersonalHidePolicy < ApplicationPolicy
  def create?
    their_own_hide? && !theirs? && in_sight?
  end

  def destroy?
    their_own_hide?
  end

  private

  def their_own_hide? = user.present? && record.user_id == user.id && membership.present? && in_this_community?

  def target_memory = record.memory || record.memory_resource&.memory

  # A hide carries no workspace_id, so ApplicationPolicy's cross-workspace guard can't see it.
  def in_this_community? = target_memory.present? && target_memory.workspace_id == Current.workspace&.id

  def theirs?
    record.memory ? record.memory.author_id == user.id : record.memory_resource.contributor_id == user.id
  end

  # What they already hid still counts as theirs to see, as the model's own check does.
  def in_sight?
    return true if (record.memory || record.memory_resource).seen_by?(user)

    if record.memory
      Memory.visible_to(user, counting_hidden_for_me: true).exists?(record.memory_id)
    else
      MemoryResource.visible_to(user, counting_hidden_for_me: true).exists?(record.memory_resource_id)
    end
  end
end
