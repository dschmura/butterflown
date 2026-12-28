class MemoryResource < ApplicationRecord
  # A photo: alt text apart from its caption, private details, an upload cleaned before anything is stored, and
  # the original kept encrypted for its contributor alone. See /docs/developer/memories.
  module Photo
    extend ActiveSupport::Concern

    DETAILS = %i[alt_text taken_on place].freeze
    # Checked on the upload's declared size before anything copies or reads it, and on the stored file.
    MAX_BYTES = 20.megabytes
    # What the form's file chooser offers; what is taken is decided by the file's contents.
    PICKER_ACCEPTS = "image/jpeg,image/png,image/gif,image/webp,image/heic,image/heif,.heic,.heif".freeze

    included do
      # Ciphertext only, attached by cleaning alone. Purged with the photo.
      has_one_attached :photo_original

      encrypts :alt_text, :taken_on, :place

      # Ciphertext: an upload under MAX_BYTES, with its nonce and tag.
      validates :photo_original, content_type: Original::STORED_AS[:content_type], size: { less_than: MAX_BYTES + 1.kilobyte }
      validates :alt_text, presence: true, if: :description_needed?
      validates :alt_text, length: { maximum: 1000 }, if: :kind_photo?
      validates :taken_on, length: { maximum: 40 }
      validates :place, length: { maximum: 200 }
      validate :details_only_on_a_photo, :cover_is_the_authors_photo, :photo_cleaned, :original_kept_by_cleaning

      # Before validation, so the raw upload is replaced before its blob is ever uploaded or saved.
      before_validation :clean_the_upload, if: :kind_photo?
    end

    def details_shown_to?(viewer) = share_details? || (viewer.present? && contributor_id == viewer.id)

    # For those it is shown to: on a memory only its author sees, it can wait until the memory is shared.
    def description_needed? = kind_photo? && (memory.nil? || memory.visibility != "only_me" || perspective?)

    # The cover, then the places its author gave, then those without one as they were added.
    def place_in_order = [ cover? ? 0 : 1, position || Float::INFINITY, id || Float::INFINITY ]

    # Every photo its contributor has on the memory, in order.
    def ids_among_its_photos
      MemoryResource.kind_photo.where(memory_id: memory_id, contributor_id: contributor_id).select(:id, :position, :cover).sort_by(&:place_in_order).map(&:id)
    end

    def ready_to_serve? = kind_photo? && photo.attached? && photo_cleaned_at.present?

    # The exact upload, decrypted. Raises Original::Unreadable for a file changed or not encrypted by this app.
    def original_bytes = Original.decrypt(photo_original.download, owner_id: contributor_id)

    # Its contributor's account deleted: the cleaned photo stays credited, the original goes.
    def let_the_original_go!
      photo_original.purge_later if photo_original.attached?
      update_columns(original_content_type: nil, original_key_fingerprint: nil)
    end

    private

    def clean_the_upload
      change = attachment_changes["photo"]
      return if change.nil? || @cleaned_upload.equal?(change.attachable)

      upload = Cleaning.upload_of(change.attachable)
      # Not copied, sniffed or measured: the size validation refuses it by its declared size, with its own message.
      return @photo_refusal = nil if over_the_size_limit?(upload)

      cleaned = clean_or_refuse(upload)
      @photo_refusal ||= upload ? (:not_cleaned unless cleaned) : :must_be_uploaded
      return if @photo_refusal

      @cleaned_upload = { io: StringIO.new(cleaned), filename: Cleaning.jpeg_name(upload[:filename]), content_type: "image/jpeg" }
      self.photo = @cleaned_upload
      self.photo_cleaned_at = Time.current
      keep_the_original(upload)
    end

    # Only once cleaning has taken it, encrypted in memory: no plaintext reaches storage or a file of ours.
    def keep_the_original(upload)
      upload[:io].rewind
      @kept_original = { io: StringIO.new(Original.encrypt(upload[:io].read, owner_id: contributor_id)), **Original::STORED_AS }
      self.photo_original = @kept_original
      self.original_content_type = Cleaning.sniffed_type(upload)
      self.original_key_fingerprint = Original.fingerprint(Original.key)
    end

    def clean_or_refuse(upload)
      @photo_refusal = nil
      upload && Cleaning.clean(upload)
    rescue Cleaning::TooLarge
      @photo_refusal = :too_large
      nil
    end

    def over_the_size_limit?(upload) = upload.present? && upload[:io].respond_to?(:size) && upload[:io].size >= MAX_BYTES

    def photo_cleaned
      errors.add(:photo, @photo_refusal) if @photo_refusal
    end

    # Nothing but the encrypted copy cleaning makes, so no caller can attach a plaintext original.
    def original_kept_by_cleaning
      change = attachment_changes["photo_original"]
      errors.add(:photo_original, :not_allowed) if change && !change.attachable.equal?(@kept_original)
    end

    def cover_is_the_authors_photo
      errors.add(:cover, :photos_only) if cover? && (!kind_photo? || perspective?)
    end

    def details_only_on_a_photo
      return if kind_photo?

      DETAILS.each { |detail| errors.add(detail, :only_on_a_photo) if self[detail].present? }
    end
  end
end
