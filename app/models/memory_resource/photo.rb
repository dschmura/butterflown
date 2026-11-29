class MemoryResource < ApplicationRecord
  # A photo: alt text apart from its caption, details shown only if its contributor chooses, and an upload
  # cleaned of its metadata before anything is stored. See /docs/developer/memories.
  module Photo
    extend ActiveSupport::Concern

    DETAILS = %i[alt_text taken_on place].freeze
    # Checked on the upload's declared size before anything copies or reads it, and on the stored file.
    MAX_BYTES = 20.megabytes

    included do
      encrypts :alt_text, :taken_on, :place

      validates :alt_text, presence: true, length: { maximum: 1000 }, if: :kind_photo?
      validates :taken_on, length: { maximum: 40 }
      validates :place, length: { maximum: 200 }
      validate :details_only_on_a_photo, :photo_cleaned

      # Before validation, so the raw upload is replaced before its blob is ever uploaded or saved.
      before_validation :clean_the_upload, if: :kind_photo?
    end

    def details_shown_to?(viewer) = share_details? || (viewer.present? && contributor_id == viewer.id)

    def ready_to_serve? = kind_photo? && photo.attached? && photo_cleaned_at.present?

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

    def details_only_on_a_photo
      return if kind_photo?

      DETAILS.each { |detail| errors.add(detail, :only_on_a_photo) if self[detail].present? }
    end
  end
end
