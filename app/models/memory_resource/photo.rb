class MemoryResource < ApplicationRecord
  # A photo: alt text apart from its caption, an upload cleaned before anything is stored, and the original kept
  # encrypted for its contributor alone. Its private details, when and where, are a file's too. See /docs/developer/memories.
  module Photo
    extend ActiveSupport::Concern

    DETAILS = %i[alt_text taken_on place].freeze
    # What a form may send of one, a memory's or a reflection's.
    SENT = [ :photo, :photo_id, :alt_text, :place, :share_details, :framing, :framed_everywhere, { moment_attributes: %i[year part day around] } ].freeze
    # Checked on the upload's declared size before anything copies or reads it, and on the stored file.
    MAX_BYTES = 20.megabytes
    # What the form's file chooser offers; what is taken is decided by the file's contents.
    PICKER_ACCEPTS = "image/jpeg,image/png,image/gif,image/webp,image/heic,image/heif,.heic,.heif".freeze

    # Nothing filled in, as an empty slot comes back.
    def self.unsaid?(attrs)
      date = attrs["moment_attributes"].to_h.stringify_keys
      [ *attrs.slice("photo", "photo_id", "alt_text", "place", "tag_words").values, *date.slice("year", "part", "day").values ].all?(&:blank?)
    end

    included do
      include CleansPhotoUpload

      # The saved photo a new one is put in place of, which goes in the same save.
      attr_accessor :replaces_id
      before_destroy :hand_over_to_its_replacement, prepend: true, if: :kind_photo?

      # Ciphertext only, attached by cleaning or shared with the contributor's own photo, which keeps it.
      has_one_attached :photo_original

      encrypts :alt_text, :taken_on, :place

      # Ciphertext: an upload under MAX_BYTES, with its nonce and tag.
      validates :photo_original, content_type: Original::STORED_AS[:content_type], size: { less_than: MAX_BYTES + 1.kilobyte }
      validates :alt_text, presence: true, if: :description_needed?
      validates :alt_text, length: { maximum: 1000 }, if: :kind_photo?
      validates :taken_on, length: { maximum: 40 }
      validates :place, length: { maximum: 200 }
      validate -> { errors.add(:framing, :invalid) unless ::Photo::Framing.valid?(framing) }
      validate :date_from_the_form, if: -> { @moment }
      validate :details_only_on_a_photo, :cover_is_the_authors_photo

      cleans_photo :photo, original: :photo_original, owner_id: :contributor_id, cleaned_at: :photo_cleaned_at, if: :kind_photo?
    end

    def details_shown_to?(viewer) = share_details? || (viewer.present? && contributor_id == viewer.id)

    def moment = @moment || Memory::Moment.parse(taken_on)

    # From the form. One it can't take is kept to show again, and what was saved stays. One cleared is blank, not nil:
    # a photo chosen from Your photos takes its own date for nil.
    def moment_attributes=(attributes)
      @moment = Memory::Moment.new(attributes)
      self.taken_on = @moment.to_edtf.to_s if @moment.valid?
    end

    # Blank says nothing of it. A photo shown whole again says so, with a part that is all of it.
    def framing=(text)
      super(text.presence || framing)
    end

    # As its contributor gave them, the date in words.
    def when_and_where = [ Memory::Moment.parse(taken_on).to_s.presence || taken_on, place ].compact_blank

    # For those it is shown to: on a memory only its author sees, it can wait until the memory is shared.
    def description_needed? = kind_photo? && (memory.nil? || memory.visibility != "only_me" || perspective?)

    # The cover, then the places its author gave, then those without one as they were added.
    def place_in_order = [ cover? ? 0 : 1, position || Float::INFINITY, id || Float::INFINITY ]

    # Every photo its contributor has on the memory, in order.
    def ids_among_its_photos
      MemoryResource.kind_photo.where(memory_id: memory_id, contributor_id: contributor_id).select(:id, :position, :cover).sort_by(&:place_in_order).map(&:id)
    end

    def ready_to_serve? = kind_photo? && photo.attached? && photo_cleaned_at.present?

    private

    # Until it is saved, and has what the other had.
    def the_one_it_replaces
      return unless new_record? && replaces_id.present?

      association(:memory).target&.own_resources&.target.to_a.find { |part| part.id.to_s == replaces_id.to_s && part.marked_for_destruction? }
    end

    # Before what goes with it does. Moved, not made again, so a name taken off stays off.
    def hand_over_to_its_replacement
      new_one = association(:memory).target&.own_resources&.target.to_a.find { |part| part.new_record? && part.kind_photo? && part.replaces_id.to_s == id.to_s }
      return unless new_one

      line = new_one.tag_words
      new_one.tag_words = nil
      new_one.save!(validate: false)
      ask_again_who_agreed
      mentions.update_all(memory_resource_id: new_one.id)
      taggings.update_all(taggable_id: new_one.id)
      # Its line is about the tags that have just come, and is done when the memory saves it in its turn.
      new_one.taggings.reset
      new_one.tag_words = line
    end

    # Their yes was to the other picture.
    def ask_again_who_agreed
      mentions.approved.where.not(mentioned_user: nil).includes(:mentioned_user).each do |mention|
        mention.update_columns(state_changed_at: Time.current, **opening_state(mention.mentioned_user, memory.author))
      end
    end

    def date_from_the_form
      return if @moment.valid?

      @moment.errors.each { |error| errors.add(:taken_on, error.type == :blank ? :needs_a_year : error.message) }
    end

    def cover_is_the_authors_photo
      errors.add(:cover, :photos_only) if cover? && (!kind_photo? || perspective?)
    end

    def details_only_on_a_photo
      return if kind_photo?

      (kind_file? ? [ :alt_text ] : DETAILS).each { |detail| errors.add(detail, :only_on_a_photo) if self[detail].present? }
    end
  end
end
