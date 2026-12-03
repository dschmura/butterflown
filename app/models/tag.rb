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

  def self.normalized(name) = name.to_s.unicode_normalize(:nfkc).squish.downcase

  private

  def normalize
    self.name = name.to_s.squish
    self.normalized_name = self.class.normalized(name)
  end
end
