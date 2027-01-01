# One piece of a memory: a written reflection, a photo or a file. See /docs/developer/memories.
class MemoryResource < ApplicationRecord
  KINDS = %w[written_reflection photo file].freeze

  include Mentioning
  include Visibility
  include Taggable
  include TaggedFromTheForm
  include Reflection
  include Photo
  include OwnedPhoto
  include ChosenPhoto
  include Keeping
  include Words
  include SeenThrough
  include Moderation::Reviewable

  belongs_to :memory, inverse_of: :resources
  belongs_to :contributor, class_name: "User"

  has_one_attached :photo
  # Once the line above has saved the photo's files, so there is something for both to hold.
  after_save :match_owned_photo, if: :kind_photo?

  encrypts :body

  enum :kind, KINDS.index_by(&:itself), prefix: true, validate: true

  validates :photo, content_type: ApplicationRecord::IMAGE_CONTENT_TYPES, size: { less_than: MemoryResource::Photo::MAX_BYTES }
  validates :content_warning, length: { maximum: 60 }
  validate :photo_attached_to_a_photo
  validate :memory_open_to_additions, on: :create

  def perspective?
    contributor_id != memory.author_id
  end

  # Someone else's written reflection on the memory: an item of its own, with its own comments.
  def reflection? = kind_written_reflection? && perspective?

  # The writer still has their reflection, but not the original it was on.
  def original_withdrawn_for?(user)
    reflection? && contributor_id == user&.id && original_for(user).nil?
  end

  # The memory it is on, only when the viewer can see it. Views reach the original through this alone:
  # a writer keeping a withdrawn reflection must not reach what it was on.
  def original_for(viewer) = Memory.visible_to(viewer).find_by(id: memory_id)

  def credit
    Memory::Credit.of(contributor, community: memory.workspace, anonymous: memory.anonymous? && !perspective?)
  end

  # Its place among the files its contributor has on the memory, from one.
  def number_among_its_files
    self.class.kind_file.where(memory_id: memory_id, contributor_id: contributor_id, id: ..id).count
  end

  private

  def photo_attached_to_a_photo
    if kind_photo?
      errors.add(:photo, :blank) unless photo.attached? || photo_id
    elsif photo.attached?
      errors.add(:photo, :only_on_a_photo)
    end
  end

  # While moderation has the whole memory hidden, nothing is added to it. See /docs/developer/moderation.
  def memory_open_to_additions
    errors.add(:memory, :hidden_by_moderation) if memory&.persisted? && Flag.holding(memory).exists?
  end
end
