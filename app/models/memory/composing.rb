class Memory
  # What the author changes from their own form: their own resources, never anyone else's reflection, and
  # the people they name. See /docs/developer/screens.
  module Composing
    extend ActiveSupport::Concern

    # Photos added in one save; each is cleaned before anything is kept, so the form asks for no more at once.
    PHOTOS_AT_A_TIME = 10

    # An empty slot the form always offers, sent back untouched.
    UNTOUCHED = ->(attrs) { attrs["id"].blank? && attrs.slice("body", "words").values.all?(&:blank?) && MemoryResource::Photo.unsaid?(attrs) }

    # A part's kind and its photo are chosen when it is added; the photo may be in other memories too.
    CHOSEN_ONCE = %w[kind photo photo_id].freeze

    included do
      has_many :own_resources, ->(memory) { where(contributor_id: memory.author_id).order(:id) }, class_name: "MemoryResource", inverse_of: :memory
      accepts_nested_attributes_for :own_resources, allow_destroy: true, reject_if: UNTOUCHED

      # Only when the form names people: a memory shared with nobody yet is still its author's alone.
      validate :someone_named, if: -> { @naming_people && visibility == "specific_people" }
      validate :keeps_its_own_resource, on: :update
      validate :photos_at_a_time, :each_photo_once
      validate :photos_described, on: :update, if: :will_save_change_to_visibility?
      before_validation :load_files_of_changed_parts, :load_what_goes_with_removed_parts, on: :update
      before_validation :label_own_parts, if: -> { defined?(@content_warning) }
      # Shared with anyone but named people, the names go, so an old grant never comes back on its own.
      before_save :let_named_people_go, unless: -> { visibility == "specific_people" }
      before_save :one_cover
      after_save { @naming_people = false }
      after_save { MemoryResource.name_new_parts!((resources.target | own_resources.target).reject(&:destroyed?)) }
    end

    # While moderation holds it, or hides any of the author's own parts, the author can't change it; deleting
    # still settles it. See /docs/developer/screens.
    def held_by_moderation?
      Flag.holding(self).exists? || MemoryResource.where(memory_id: id, contributor_id: author_id).where.not(hidden_at: nil).exists?
    end

    # One label over everything of the author's, as the form asks for it.
    def content_warning = defined?(@content_warning) ? @content_warning : own_parts.filter_map(&:content_warning).first

    def content_warning=(label)
      @content_warning = label.to_s.strip.presence
    end

    def person_ids = accesses.reject(&:marked_for_destruction?).map(&:user_id)

    def person_ids=(ids)
      @naming_people = true
      wanted = Array(ids).compact_blank.map(&:to_i).uniq
      accesses.each { |access| access.mark_for_destruction unless wanted.include?(access.user_id) }
      (wanted - accesses.map(&:user_id)).each { |user_id| accesses.build(user_id: user_id) }
    end

    # An empty slot for the form to offer.
    def new_part(kind) = MemoryResource.new(kind: kind)

    # The author's own resources for their form, unsaved ones included.
    def own_parts = new_record? ? resources.select { |resource| resource.contributor_id == author_id } : own_resources.to_a

    # Everything their form shows of what is saved, read at once however many photos there are.
    def load_own_parts
      photos, others = own_parts.partition(&:kind_photo?)
      # After a refusal each has its tags as they were typed.
      tagged = own_parts.select { |part| !part.kind_written_reflection? && part.tag_words_shown.nil? }
      { rich_text_words: others, Photo::ON_A_MEMORY => photos, { taggings: :tag } => tagged }.each do |association, records|
        ActiveRecord::Associations::Preloader.new(records: records, associations: association).call if records.any?
      end
    end

    private

    # Checking a changed part, whatever its kind, reads both photo attachments; several are read at once.
    def load_files_of_changed_parts
      changed = own_resources.target.select { |part| (part.kind_photo? ? part.changed? : part.changed_for_autosave?) && part.persisted? && !part.marked_for_destruction? }
      ActiveRecord::Associations::Preloader.new(records: changed, associations: %i[photo_attachment photo_original_attachment]).call if changed.any?
    end

    # What is destroyed with each is read at once, however many go.
    def load_what_goes_with_removed_parts
      removed = own_resources.target.select { |part| !part.kind_written_reflection? && part.marked_for_destruction? }
      dependents = MemoryResource.reflect_on_all_associations(:has_many).select { |found| found.options[:dependent] == :destroy }.map(&:name)
      ActiveRecord::Associations::Preloader.new(records: removed, associations: dependents).call if removed.any?
    end

    def photos_at_a_time
      parts = new_record? ? own_parts : own_resources.target
      added = parts.count { |part| part.new_record? && part.kind_photo? && !part.chosen_photo? && !part.marked_for_destruction? }
      errors.add(:base, :too_many_photos, count: PHOTOS_AT_A_TIME) if added > PHOTOS_AT_A_TIME
    end

    def each_photo_once
      errors.add(:base, :photo_twice) if MemoryResource.photo_twice?(new_record? ? own_parts : own_resources.target)
    end

    # Sharing checks the photos the form didn't send, too: they may have waited for a description.
    def photos_described
      missing = own_parts.reject(&:marked_for_destruction?).select { |part| part.description_needed? && part.alt_text.blank? }
      return if missing.empty?

      missing.each { |part| part.errors.add(:alt_text, :blank) unless part.errors.added?(:alt_text, :blank) }
      errors.add(:"own_resources.alt_text", :blank) unless errors.include?(:"own_resources.alt_text")
    end

    # Before the parts are saved, so the one chosen never meets the one it replaces (the index allows one).
    def one_cover
      parts = new_record? ? own_parts : own_resources.target
      *replaced, chosen = parts.select { |part| part.cover? && part.cover_changed? }
      return unless chosen

      replaced.each { |part| part.cover = false }
      MemoryResource.where(memory_id: id, cover: true).where.not(id: chosen.id).update_all(cover: false) if persisted?
    end

    def let_named_people_go
      accesses.each(&:mark_for_destruction)
    end

    def label_own_parts
      own_parts.each { |part| part.content_warning = @content_warning }
    end

    def someone_named
      errors.add(:person_ids, :blank) if person_ids.empty?
    end

    def keeps_its_own_resource
      return if own_resources.target.empty?

      errors.add(:base, :needs_a_resource) if own_parts.reject(&:marked_for_destruction?).empty?
    end
  end
end
