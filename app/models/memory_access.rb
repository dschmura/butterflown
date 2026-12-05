# One person a memory's author named. It grants sight only while the memory is shared beyond its
# author. See /docs/developer/memory-visibility.
class MemoryAccess < ApplicationRecord
  belongs_to :memory
  belongs_to :user, optional: true

  validates :user_id, uniqueness: { scope: :memory_id }
  validate :user_is_a_member
  validate :not_the_author
  validate :not_blocked_by_the_author

  private

  # Missing, or no one at all, reads like anyone who isn't a member.
  def user_is_a_member
    return if memory.nil?
    errors.add(:user, :not_a_member) unless memory.workspace.memberships.kept.exists?(user: user)
  end

  def not_the_author
    errors.add(:user, :the_author) if memory && user && user.id == memory.author_id
  end

  # Only the author's own block, which they know of: a block against them is never told. See /docs/developer/screens.
  def not_blocked_by_the_author
    return if memory.nil? || user.nil? || errors.added?(:user, :not_a_member)

    blocked = Block.where(blocker_id: memory.author_id, blocked_id: user.id)
      .merge(Block.where(workspace: memory.workspace).or(Block.where(everywhere: true)))
    errors.add(:user, :blocked_by_you) if blocked.exists?
  end
end
