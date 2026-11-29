# One person a memory's author named. It grants sight only while the memory is shared beyond its
# author. See /docs/developer/memory-visibility.
class MemoryAccess < ApplicationRecord
  belongs_to :memory
  belongs_to :user

  validates :user_id, uniqueness: { scope: :memory_id }
  validate :user_is_a_member
  validate :no_block_with_the_author

  private

  def user_is_a_member
    return if memory.nil? || user.nil?
    errors.add(:user, :not_a_member) unless memory.workspace.memberships.kept.exists?(user: user)
  end

  # The same words as for a non-member, so naming someone never tells the author about a block.
  def no_block_with_the_author
    return if memory.nil? || user.nil?
    errors.add(:user, :not_a_member) if Block.between(memory.author_id, [ user.id ], workspace: memory.workspace).exists?
  end
end
