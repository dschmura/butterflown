# A memory or resource that carries its community's tags. See /docs/developer/tags.
module Taggable
  extend ActiveSupport::Concern

  included do
    has_many :taggings, as: :taggable, dependent: :delete_all
    has_many :tags, through: :taggings
  end

  # Returns the tagging, persisted or carrying its errors; TaggingPolicy decides who may.
  def tag_with(name, by:)
    taggings.create(tag: Tag.named(name, community: tagged_community), added_by: by)
  end

  private

  def tagged_community = is_a?(Memory) ? workspace : memory.workspace
end
