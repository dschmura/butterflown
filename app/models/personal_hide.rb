# "Hide for me": one person taking a resource out of their own sight. Nobody is told and nothing is
# logged; they take it off whenever they like. See /docs/developer/moderation.
class PersonalHide < ApplicationRecord
  belongs_to :user
  belongs_to :memory_resource

  validates :memory_resource_id, uniqueness: { scope: :user_id }
  validate :within_their_sight, on: :create

  private

  def within_their_sight
    return if user && memory_resource && MemoryResource.visible_to(user, counting_hidden_for_me: true).exists?(memory_resource.id)

    errors.add(:memory_resource, :not_visible)
  end
end
