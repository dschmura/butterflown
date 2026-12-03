# A tag on a memory or one of its resources. Read only where what it is on can be seen; it never lets
# anyone see more. See /docs/developer/tags.
class Tagging < ApplicationRecord
  TAGGABLE_TYPES = %w[Memory MemoryResource].freeze
  # Tags one memory or resource holds: plenty to find it by, too few to flood a community's words.
  PER_ITEM = 20

  belongs_to :tag
  belongs_to :taggable, polymorphic: true
  belongs_to :added_by, class_name: "User"

  validates :tag_id, uniqueness: { scope: [ :taggable_type, :taggable_id ] }
  validate :on_a_memory_of_the_tags_community
  validate :room_on_what_it_is_on, on: :create

  scope :visible_to, ->(user) {
    where(taggable_type: "Memory", taggable_id: Memory.visible_to(user).select(:id))
      .or(where(taggable_type: "MemoryResource", taggable_id: MemoryResource.visible_to(user).select(:id)))
  }

  # Nil when what it was on is gone: the target is polymorphic, so no foreign key clears it.
  def memory = taggable.is_a?(Memory) ? taggable : taggable&.memory

  # On an anonymous memory, who added a tag isn't shown when it was its author: that would say who wrote it.
  def added_by_shown? = memory.present? && !(memory.anonymous? && added_by_id == memory.author_id)

  private

  def on_a_memory_of_the_tags_community
    return if TAGGABLE_TYPES.include?(taggable_type) && memory && tag && memory.workspace_id == tag.workspace_id

    errors.add(:taggable, :not_taggable)
  end

  def room_on_what_it_is_on
    return unless taggable_id

    errors.add(:tag_id, :too_many, count: PER_ITEM) if Tagging.where(taggable_type: taggable_type, taggable_id: taggable_id).count >= PER_ITEM
  end
end
