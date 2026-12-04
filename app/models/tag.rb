# One community's word for finding memories: a keyword or some context, never a person (that is a
# Mention). It needs no consent and grants no sight. See /docs/developer/tags.
class Tag < ApplicationRecord
  include Tenanted

  NAME_LIMIT = 60

  has_many :taggings, dependent: :delete_all

  before_validation :normalize

  validates :name, presence: true, length: { maximum: NAME_LIMIT }
  validates :normalized_name, uniqueness: { scope: :workspace_id }

  # The community's tag by that name, whatever its case, spacing or Unicode form; built, not saved, when
  # it is new, so nothing joins the vocabulary before a tagging is allowed (Taggable#tag_with saves it).
  def self.for(name, community:)
    find_by(workspace: community, normalized_name: normalized(name)) || new(workspace: community, name: name)
  end

  # The community's words on what this viewer can see, less memories by people they blocked. A word only on what
  # they can't see stays unknown to them.
  def self.known_to(viewer, community:) = where(id: taggings_seen_by(viewer, community: community).select(:tag_id))

  def self.most_used_by(viewer, community:, limit:)
    used = taggings_seen_by(viewer, community: community).group(:tag_id, "tags.normalized_name")
      .order(Arel.sql("COUNT(*) DESC"), "tags.normalized_name").limit(limit).count.keys.map(&:first)
    where(id: used).index_by(&:id).values_at(*used)
  end

  def self.taggings_seen_by(viewer, community:)
    shown = Memory.visible_to(viewer).hiding_authors_blocked_by(viewer).where(workspace_id: community.id).select(:id)
    on_shown = Tagging.where(taggable_type: "Memory", taggable_id: shown)
      .or(Tagging.where(taggable_type: "MemoryResource", taggable_id: MemoryResource.where(memory_id: shown).select(:id)))
    Tagging.visible_to(viewer).merge(on_shown).joins(:tag).where(tags: { workspace_id: community.id })
  end
  private_class_method :taggings_seen_by

  def self.normalized(name) = visible(name).unicode_normalize(:nfkc).squish.downcase

  # Without zero-width and direction marks (Unicode format characters), which look like nothing.
  def self.visible(name) = name.to_s.gsub(/\p{Cf}/, "")

  private

  def normalize
    self.name = self.class.visible(name).squish
    self.normalized_name = self.class.normalized(name)
  end
end
