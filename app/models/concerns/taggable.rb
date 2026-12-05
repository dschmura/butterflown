# A memory or resource that carries its community's tags. See /docs/developer/tags.
module Taggable
  extend ActiveSupport::Concern

  included do
    has_many :taggings, as: :taggable, dependent: :delete_all
    has_many :tags, through: :taggings
  end

  # Returns the tagging, persisted or carrying its errors; TaggingPolicy decides who may. A new tag is
  # saved with its tagging, in one transaction, so a refused tagging leaves no word behind.
  def tag_with(name, by:, again: false)
    tag = Tag.for(name, community: tagged_community)
    tagging = taggings.build(tag: tag, added_by: by)
    unless tag.valid?
      return tag_with_theirs(tagging, name, by) if !again && tag.errors.of_kind?(:normalized_name, :taken)

      return tagging.tap { tagging.errors.add(:tag, :invalid) }
    end

    transaction(requires_new: true) do
      tag.save! if tag.new_record?
      raise ActiveRecord::Rollback unless tagging.save
    end
    tagging
  rescue ActiveRecord::RecordNotUnique
    raise if again

    tag_with_theirs(tagging, name, by)
  end

  private

  # Someone saved the same word, or the same tag here, a moment before: try once more, finding theirs.
  def tag_with_theirs(tagging, name, by)
    association(:taggings).target.delete(tagging)
    tag_with(name, by: by, again: true)
  end

  def tagged_community = is_a?(Memory) ? workspace : memory.workspace
end
