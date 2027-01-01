class MemoryResource
  # The tags a photo or a file is given on the form that holds it: one line of words, with commas between. What the line
  # said when it was shown comes back with it, so someone else's tag, added meanwhile, stays. See /docs/developer/tags.
  module TaggedFromTheForm
    extend ActiveSupport::Concern

    TAG_FIELDS = %i[tag_words tag_words_shown].freeze

    included do
      attr_writer :tag_words
      attr_accessor :tag_words_shown

      validate :tag_words_can_be_held, if: :tag_words_changed?
      after_save :tag_from_the_form, if: :tag_words_changed?
      after_rollback { @tag_words, self.tag_words_shown = @typed_tags if @typed_tags }
      after_commit { @typed_tags = nil }
    end

    # A tag with a comma in it would come back as two, so the line leaves it out and the Tags page changes it.
    def tag_words
      @tag_words || changeable_taggings.map { |tagging| tagging.tag.name }.reject { |name| name.include?(",") }.sort_by(&:downcase).join(", ")
    end

    # Its tags are no change of its own, which saving the memory would otherwise pass over.
    def changed_for_autosave? = super || tag_words_changed?

    private

    def tag_words_changed? = !@tag_words.nil? && (words_added.any? || words_taken_out.any?)

    def words_added = named_in(@tag_words).except(*named_in(tag_words_shown).keys)

    def words_taken_out = named_in(tag_words_shown).except(*named_in(@tag_words).keys)

    def named_in(line) = line.to_s.split(",").map { |name| Tag.visible(name).squish }.compact_blank.index_by { |name| Tag.normalized(name) }

    # Those its contributor put on it, and all of them on a memory of theirs.
    def changeable_taggings = taggings_with_words.select { |tagging| !perspective? || tagging.added_by_id == contributor_id }

    # One put in place of another is handed that one's as it is saved.
    def taggings_with_words
      going = the_one_it_replaces
      return going.taggings.includes(:tag) if going

      ActiveRecord::Associations::Preloader.new(records: [ self ], associations: { taggings: :tag }).call unless new_record? || taggings.loaded?
      taggings
    end

    def taggings_taken_off = changeable_taggings.select { |tagging| words_taken_out.key?(tagging.tag.normalized_name) }

    def new_tag_words = words_added.except(*taggings_with_words.map { |tagging| tagging.tag.normalized_name }).values

    def tag_words_can_be_held
      errors.add(:tag_words, :too_long, count: Tag::NAME_LIMIT) if new_tag_words.any? { |name| name.length > Tag::NAME_LIMIT }
      errors.add(:tag_words, :too_many, count: Tagging::PER_ITEM) if taggings_with_words.size - taggings_taken_off.size + new_tag_words.size > Tagging::PER_ITEM
    end

    def tag_from_the_form
      names, gone = new_tag_words, taggings_taken_off
      # For the form to show again, should the save they are part of not go through.
      @typed_tags = [ @tag_words, tag_words_shown ]
      @tag_words = self.tag_words_shown = nil
      taggings.destroy(gone) if gone.any?
      names.each { |name| tag_with(name, by: perspective? ? contributor : memory.author) }
    end
  end
end
