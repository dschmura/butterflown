class Memory
  # The tags its author gives it from the memory's form: words to tick, and one line for any other. Someone else's tag,
  # added while the form was open, stays. See /docs/developer/tags.
  module TaggedByItsAuthor
    extend ActiveSupport::Concern

    # Words the form offers at most; any other is typed.
    WORDS_OFFERED = 12

    included do
      attr_reader :tag_others

      validate :tags_can_be_held, if: :tagging_from_the_form?
      after_save :tag_from_the_form, if: :tagging_from_the_form?
    end

    # The words on it first, then the community's most used that its author can see.
    def tags_offered = @tags_offered ||= (own_tags + words_known).uniq.first([ WORDS_OFFERED, own_tags.size ].max)

    def tag_marked?(tag) = tag_marks.key?(tag.id.to_s) ? tag_marks[tag.id.to_s] != "0" : own_tags.include?(tag)

    # What ticking a word sends: "kept" for one already on it, so one taken off meanwhile isn't put back.
    def tag_mark(tag) = own_tags.include?(tag) ? "kept" : "1"

    def tag_marks=(marks)
      @tag_marks = marks.to_h.to_h { |id, mark| [ id.to_s, mark.to_s ] }
    end

    def tag_others=(text)
      @tag_others = text.to_s
    end

    private

    def tagging_from_the_form? = !@tag_marks.nil? || !@tag_others.nil?

    def tag_marks = @tag_marks || {}

    def own_tags = @own_tags ||= new_record? ? [] : tags.order(:normalized_name).to_a

    def words_known = Tag.most_used_by(author, community: workspace, limit: WORDS_OFFERED)

    def unticked_tags = own_tags.select { |tag| tag_marks[tag.id.to_s] == "0" }

    # A word its author can't see isn't added, and nothing says so.
    def new_tag_names
      ticked = Tag.known_to(author, community: workspace).where(id: tag_marks.select { |_id, mark| mark == "1" }.keys).map(&:name)
      typed = tag_others.to_s.split(",").map { |name| Tag.visible(name).squish }.compact_blank
      staying = (own_tags - unticked_tags).map(&:normalized_name)
      (ticked + typed).uniq { |name| Tag.normalized(name) }.reject { |name| staying.include?(Tag.normalized(name)) }
    end

    def tags_can_be_held
      names = new_tag_names
      errors.add(:tag_others, :too_long, count: Tag::NAME_LIMIT) if names.any? { |name| name.length > Tag::NAME_LIMIT }
      errors.add(:tag_others, :too_many, count: Tagging::PER_ITEM) if own_tags.size - unticked_tags.size + names.size > Tagging::PER_ITEM
    end

    def tag_from_the_form
      names, gone = new_tag_names, unticked_tags
      taggings.where(tag: gone).destroy_all if gone.any?
      names.each { |name| tag_with(name, by: author) }
      @tag_marks = @tag_others = @own_tags = @tags_offered = nil
    end
  end
end
