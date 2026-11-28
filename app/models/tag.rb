# One community's word for finding memories: a keyword or some context, never a person (that is a
# Mention). It needs no consent and grants no sight. See /docs/developer/tags.
class Tag < ApplicationRecord
  include Tenanted

  has_many :taggings, dependent: :delete_all

  before_validation :normalize

  validates :name, presence: true, length: { maximum: 60 }
  validates :normalized_name, uniqueness: { scope: :workspace_id }

  # The community's tag by that name, whatever its case or spacing, made the first time it is used.
  def self.named(name, community:)
    find_or_create_by!(workspace: community, normalized_name: normalized(name)) { |tag| tag.name = name.to_s.squish }
  end

  def self.normalized(name) = name.to_s.squish.downcase

  private

  def normalize
    self.name = name.to_s.squish
    self.normalized_name = self.class.normalized(name)
  end
end
