class MentionPolicy < ApplicationPolicy
  def create?
    return false unless user && record.mentioned_by_id == user.id && in_the_memorys_community?
    return false unless membership&.may_tag? && Memory.visible_to(user).exists?(memory.id)
    return false if memory.tag_rule == "author" && !authored?

    record.mentioned_user.nil? || authored? || Memory.visible_to(record.mentioned_user, counting_hidden_for_me: true).exists?(memory.id)
  end

  def update?
    user.present? && record.mentioned_user_id == user.id
  end

  # From inside the memory's community, by a current member, like adding one.
  def destroy?
    user.present? && in_the_memorys_community? && membership.present? && (record.mentioned_by_id == user.id || authored?)
  end

  private

  def memory
    record.memory_resource.memory
  end

  def authored?
    memory.author_id == user&.id
  end

  # A mention carries no workspace_id, so ApplicationPolicy's cross-workspace guard can't see it.
  def in_the_memorys_community?
    memory.workspace_id == Current.workspace&.id
  end
end
