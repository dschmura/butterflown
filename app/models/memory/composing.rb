class Memory
  # What the author changes from their own form: their own resources, never anyone else's reflection, and
  # the people they name. See /docs/developer/screens.
  module Composing
    extend ActiveSupport::Concern

    # Photos added in one save; each is cleaned before anything is kept, so the form asks for no more at once.
    PHOTOS_AT_A_TIME = 10

    # An empty slot the form always offers, sent back untouched.
    UNTOUCHED = ->(attrs) { attrs["id"].blank? && attrs.slice("body", "words", "photo", "alt_text", "taken_on", "place").values.all?(&:blank?) }

    included do
      has_many :own_resources, ->(memory) { where(contributor_id: memory.author_id).order(:id) }, class_name: "MemoryResource"
      accepts_nested_attributes_for :own_resources, allow_destroy: true, reject_if: UNTOUCHED

      # Only when the form names people: a memory shared with nobody yet is still its author's alone.
      validate :someone_named, if: -> { @naming_people && visibility == "specific_people" }
      validate :keeps_its_own_resource, on: :update
      validate :photos_at_a_time
      before_validation :label_own_parts, if: -> { defined?(@content_warning) }
      # Shared with anyone but named people, the names go, so an old grant never comes back on its own.
      before_save :let_named_people_go, unless: -> { visibility == "specific_people" }
      after_save { @naming_people = false }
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

    private

    def photos_at_a_time
      parts = new_record? ? own_parts : own_resources.target
      added = parts.count { |part| part.new_record? && part.kind_photo? && !part.marked_for_destruction? }
      errors.add(:base, :too_many_photos, count: PHOTOS_AT_A_TIME) if added > PHOTOS_AT_A_TIME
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
