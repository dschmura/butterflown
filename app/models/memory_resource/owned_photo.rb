class MemoryResource < ApplicationRecord
  # The contributor's own record of a photo on a memory, kept the same as it and holding the same stored files,
  # until everything reads from there. See /docs/developer/memories.
  module OwnedPhoto
    extend ActiveSupport::Concern

    # Ours to its.
    COPIED = { "alt_text" => "description", "taken_on" => "taken_on", "place" => "place", "photo_cleaned_at" => "cleaned_at",
               "original_content_type" => "original_content_type", "original_key_fingerprint" => "original_key_fingerprint" }.freeze

    included do
      belongs_to :owned_photo, class_name: "::Photo", foreign_key: :photo_id, optional: true, dependent: :destroy
    end

    # The photo as its contributor keeps it. The part's own files answer only until it has a record of theirs.
    def image = owned_photo ? owned_photo.image : photo

    def image_original = owned_photo ? owned_photo.image_original : photo_original

    def ready_to_serve? = kind_photo? && (owned_photo ? owned_photo.ready_to_serve? : super)

    def original_bytes = owned_photo ? owned_photo.original_bytes : super

    def let_the_original_go!
      super
      owned_photo&.let_the_original_go!
    end

    private

    def match_owned_photo
      return unless photo_id.nil? || COPIED.keys.any? { |name| saved_change_to_attribute?(name) }

      new_files = photo_id.nil? || saved_change_to_photo_cleaned_at?
      # Asked for by id: a lookup beside each changed photo's own update, and none for the rest.
      own = ::Photo.find_by(id: photo_id) || ::Photo.new(owner: contributor)
      # Checked and cleaned here already, and a photo refuses files that didn't come through its own cleaning.
      own.assign_attributes(COPIED.to_h { |ours, its| [ its, self[ours] ] })
      own.save!(validate: false)
      own.hold!(image: photo.blob, image_original: photo_original.blob) if new_files
      update_columns(photo_id: own.id) if photo_id.nil?
      association(:owned_photo).reset
    end
  end
end
