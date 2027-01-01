# A person's photo, theirs across every community, whether or not a memory uses it. See /docs/developer/memories.
class Photo < ApplicationRecord
  include CleansPhotoUpload
  include Uses
  include Deletion

  # What to read before showing several of a memory's, so each isn't asked for on its own.
  ON_A_MEMORY = { owned_photo: :image_attachment }.freeze

  belongs_to :owner, class_name: "User", inverse_of: :photos
  # The memories it is on, through their parts. One still on a memory isn't deleted from under it.
  has_many :parts, class_name: "MemoryResource", inverse_of: :owned_photo, dependent: :restrict_with_exception

  scope :in_no_memory, -> { where.missing(:parts) }
  scope :in_several_memories, -> { joins(:parts).group(:id).having("COUNT(*) > 1") }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  has_one_attached :image
  # Ciphertext only, attached by cleaning alone.
  has_one_attached :image_original

  encrypts :description, :taken_on, :place

  cleans_photo :image, original: :image_original, owner_id: :owner_id, cleaned_at: :cleaned_at

  validates :image, presence: true, content_type: IMAGE_CONTENT_TYPES, size: { less_than: MemoryResource::Photo::MAX_BYTES }
  # Ciphertext: an upload under MAX_BYTES, with its nonce and tag.
  validates :image_original, content_type: MemoryResource::Photo::Original::STORED_AS[:content_type],
                             size: { less_than: MemoryResource::Photo::MAX_BYTES + 1.kilobyte }
  validates :description, length: { maximum: 1000 }
  validates :taken_on, length: { maximum: 40 }
  validates :place, length: { maximum: 200 }

  # What names those not described yet, read at once.
  def self.load_file_names_of(photos)
    undescribed = photos.reject { |photo| photo.description.present? }
    ActiveRecord::Associations::Preloader.new(records: undescribed, associations: { image_attachment: :blob }).call if undescribed.any?
  end

  # What it takes up, known before it is stored.
  def bytes_kept = [ image, image_original ].select(&:attached?).sum { |file| file.blob.byte_size }

  # As its owner gave them, the date in words.
  def when_and_where = [ Memory::Moment.parse(taken_on).to_s.presence || taken_on, place ].compact_blank

  def ready_to_serve? = image.attached? && cleaned_at.present?

  # Files a memory's photo has already cleaned and sealed, held by both; each goes once neither holds it. Written
  # straight in: attaching would clean them again, and look into a sealed original.
  def hold!(files)
    files.each do |name, blob|
      held = ActiveStorage::Attachment.find_by(record: self, name: name)
      next if held&.blob_id == blob&.id

      held&.purge_later
      ActiveStorage::Attachment.insert!({ record_type: self.class.name, record_id: id, name: name, blob_id: blob.id }) if blob
    end
    reload
  end
end
