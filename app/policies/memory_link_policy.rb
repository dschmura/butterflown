# Taking a link off a memory: its upstream author alone, from inside a community that takes changes.
# See /docs/developer/memories.
class MemoryLinkPolicy < ApplicationPolicy
  def destroy?
    user.present? && membership.present? && record.removed_at.nil? && record.upstream.author_id == user.id &&
      record.upstream.workspace.accepts_new_memories?
  end
end
