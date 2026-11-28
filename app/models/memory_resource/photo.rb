class MemoryResource < ApplicationRecord
  # A photo: alt text apart from its caption, details shown only if its contributor chooses, and a stored file
  # cleaned of the location a phone embeds before it is served. See /docs/developer/memories.
  module Photo
    extend ActiveSupport::Concern

    DETAILS = %i[alt_text taken_on place].freeze

    included do
      encrypts :alt_text, :taken_on, :place

      validates :alt_text, presence: true, length: { maximum: 1000 }, if: :kind_photo?
      validates :taken_on, length: { maximum: 40 }
      validates :place, length: { maximum: 200 }
      validate :details_only_on_a_photo

      after_create_commit :clean_photo_later, if: :kind_photo?
    end

    def details_shown_to?(viewer) = share_details? || contributor_id == viewer&.id

    # Served only once the stored file has been cleaned.
    def ready_to_serve? = kind_photo? && photo.attached? && photo_cleaned_at.present?

    # Replaces the stored file with a copy stripped of its metadata, the embedded location with it. The copy is
    # made by Active Storage's configured variant processor, so it decodes in the sandboxed cell when that is on.
    def clean_photo!
      return if photo_cleaned_at.present? || !photo.attached?

      cleaned = photo.variant(saver: { strip: true }).processed.download
      photo.attach(io: StringIO.new(cleaned), filename: photo.filename.to_s, content_type: photo.content_type)
      update_column(:photo_cleaned_at, Time.current)
    end

    private

    def clean_photo_later = PhotoCleaningJob.perform_later(self)

    def details_only_on_a_photo
      return if kind_photo?

      DETAILS.each { |detail| errors.add(detail, :only_on_a_photo) if self[detail].present? }
    end
  end
end
