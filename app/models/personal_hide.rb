# "Hide for me": one person taking a resource, or a whole memory and everything under it, out of their own
# sight. Nobody is told and nothing is logged; they take it off whenever they like. See /docs/developer/moderation.
class PersonalHide < ApplicationRecord
  belongs_to :user
  belongs_to :memory_resource, optional: true
  belongs_to :memory, optional: true

  validates :memory_resource_id, uniqueness: { scope: :user_id }, allow_nil: true
  validates :memory_id, uniqueness: { scope: :user_id }, allow_nil: true
  validate :one_target
  validate :within_their_sight, :not_their_own_memory, on: :create

  private

  def one_target
    errors.add(:base, :one_target) unless memory_id.nil? ^ memory_resource_id.nil?
  end

  def within_their_sight
    if memory_resource_id
      seen = user && MemoryResource.visible_to(user, counting_hidden_for_me: true).exists?(memory_resource_id)
      errors.add(:memory_resource, :not_visible) unless seen
    elsif memory_id
      seen = user && Memory.visible_to(user, counting_hidden_for_me: true).exists?(memory_id)
      errors.add(:memory, :not_visible) unless seen
    end
  end

  def not_their_own_memory
    errors.add(:memory, :your_own) if memory && memory.author_id == user_id
  end
end
