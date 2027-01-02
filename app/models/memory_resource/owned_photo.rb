class MemoryResource < ApplicationRecord
  # The contributor's own record of a photo on a memory, kept the same as it and holding the same stored files,
  # until everything reads from there. See /docs/developer/memories.
  module OwnedPhoto
    extend ActiveSupport::Concern

    # Ours to its.
    COPIED = { "alt_text" => "description", "taken_on" => "taken_on", "place" => "place", "photo_cleaned_at" => "cleaned_at",
               "framing" => "framing", "original_content_type" => "original_content_type", "original_key_fingerprint" => "original_key_fingerprint" }.freeze

    WORDS = COPIED.slice("alt_text", "taken_on", "place").freeze

    included do
      belongs_to :owned_photo, class_name: "::Photo", foreign_key: :photo_id, optional: true, inverse_of: :parts
      # Asked for on a form, for that save alone. An attribute, so that ticking it is a change to save.
      attribute :framed_everywhere, :boolean
      # It stays theirs once off the memory, so one without a record yet gets it first.
      before_destroy :match_owned_photo, if: -> { kind_photo? && photo_id.nil? }
      after_rollback -> { self.photo_id = nil }, on: :create, if: -> { @photo_made }
      after_destroy :let_go_of_a_deleted_accounts_photo, if: :photo_id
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

    # Nobody is left to keep it for.
    def let_go_of_a_deleted_accounts_photo
      photo = ::Photo.find_by(id: photo_id)
      photo.destroy! if photo&.owner&.deleted? && photo.parts.none?
    end

    def match_owned_photo
      chosen = saved_change_to_photo_id?
      # One never framed here has no way to pass on, and blank would show what another memory leaves out.
      everywhere = framed_everywhere? && framing.present?
      changed = photo_id.nil? ? COPIED.keys : COPIED.keys.select { |name| saved_change_to_attribute?(name) || (everywhere && name == "framing") }
      return unless chosen || changed.any?

      new_files = !chosen && (photo_id.nil? || saved_change_to_photo_cleaned_at?)
      # Asked for by id: a lookup beside each changed photo's own update, and none for the rest.
      own = photo_id ? ::Photo.find_by(id: photo_id) : ::Photo.new(owner: contributor)
      # Its owner deleted it while this was being saved, and it stays deleted.
      return if own.nil?

      # Only what changed: the rest may be older than the photo's own, after a hold. Checked and cleaned here already,
      # and a photo refuses files that didn't come through its own cleaning.
      own.assign_attributes(COPIED.slice(*changed).to_h { |ours, its| [ its, self[ours] ] })
      reworded = own.persisted? && (own.changed & WORDS.values).any?
      own.save!(validate: false)
      own.hold!(image: photo.blob, image_original: photo_original.blob) if new_files
      hold_the_files_of(own) if chosen
      own.reword_other_uses(except: self) if reworded
      own.frame_other_uses(except: self) if everywhere
      photo_id.nil? ? name_the_photo_made(own) : catch_up_with(own)
      association(:owned_photo).reset
    end

    # Undone with its save, it is no photo of theirs to choose, and the form asks for the file again.
    def name_the_photo_made(own)
      update_columns(photo_id: own.id)
      @photo_made = true
    end

    # Words changed elsewhere while this one couldn't be.
    def catch_up_with(own)
      newer = OwnedPhoto::WORDS.to_h { |ours, its| [ ours, own[its] ] }.reject { |ours, words| self[ours] == words }
      update_columns(newer) if newer.any?
    end

    # Held here too, as every photo's are until nothing reads a part's own files.
    def hold_the_files_of(own)
      { photo: own.image, photo_original: own.image_original }.select { |_name, file| file.attached? }.each do |name, file|
        ActiveStorage::Attachment.insert!({ record_type: self.class.name, record_id: id, name: name, blob_id: file.blob.id })
      end
      association(:photo_attachment).reset
      association(:photo_original_attachment).reset
    end
  end
end
