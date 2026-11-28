# A memory or resource that carries its community's tags. See /docs/developer/tags.
module Taggable
  extend ActiveSupport::Concern

  included do
    has_many :taggings, as: :taggable, dependent: :delete_all
    has_many :tags, through: :taggings
  end

  # Returns the tagging, persisted or carrying its errors; TaggingPolicy decides who may. A new tag is
  # saved with its tagging, in one transaction, so a refused tagging leaves no word behind.
  def tag_with(name, by:)
    tag = Tag.for(name, community: tagged_community)
    tagging = taggings.build(tag: tag, added_by: by)
    return tagging.tap { tagging.errors.add(:tag, :invalid) } unless tag.valid?

    transaction do
      tag.save! if tag.new_record?
      raise ActiveRecord::Rollback unless tagging.save
    end
    tagging
  end

  private

  def tagged_community = is_a?(Memory) ? workspace : memory.workspace
end
