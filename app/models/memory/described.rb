class Memory
  # What the author may say about the whole memory: a title, when it happened and where. All optional.
  # See /docs/developer/memories.
  module Described
    extend ActiveSupport::Concern

    # What a page may show of them; `happened` in words.
    Description = Data.define(:title, :happened, :place)

    included do
      %i[title place].each { |name| normalizes name, with: ->(text) { text.squish.presence } }
      encrypts :title, :happened, :place

      validates :title, length: { maximum: 120 }
      validates :place, length: { maximum: 200 }
      validate :moment_from_the_form, if: -> { @moment_from_the_form }

      # The year alone, not encrypted, so the database can find and order by it.
      before_save -> { self.happened_year = year_of_date }, if: :will_save_change_to_happened?
    end

    class_methods do
      # Each memory's description by its id, for those that have one. They belong to no part, so nothing hides them
      # on their own: they show only to someone who sees every part the author made.
      def describe_for(viewer, memories)
        described = memories.select(&:described?)
        return {} if described.empty?

        kept_from_viewer = authors_parts_kept_from(viewer).where(memory_id: described.map(&:id)).distinct.pluck(:memory_id)
        described.reject { |memory| kept_from_viewer.include?(memory.id) }.to_h { |memory| [ memory.id, memory.description ] }
      end

      # Only where they may see the date, or finding it by its year would tell them.
      def happening_in(years, viewer:)
        where(happened_year: years).where.not(id: authors_parts_kept_from(viewer).select(:memory_id))
      end

      # Every year they could find something by, earliest first.
      def years_shown_to(viewer) = happening_in(1000.., viewer: viewer).distinct.order(:happened_year).pluck(:happened_year)

      # With no date, or none they may see.
      def undated_for(viewer) = where(happened_year: nil).or(where(id: authors_parts_kept_from(viewer).select(:memory_id)))

      private

      def authors_parts_kept_from(viewer)
        MemoryResource.joins(:memory).where("memory_resources.contributor_id = memories.author_id")
          .where.not(id: MemoryResource.visible_to(viewer).select(:id))
      end
    end

    def described? = [ title, happened, place ].any?(&:present?)

    # Everything said, for a page that has already settled who is reading; describe_for asks.
    def description
      Description.new(title: title, happened: Moment.parse(happened).to_s.presence, place: place) if described?
    end

    def moment = @moment ||= Moment.parse(happened)

    # From the form. One it can't take is kept to show again, and what was saved stays.
    def moment_attributes=(attributes)
      @moment = Moment.new(attributes)
      @moment_from_the_form = true
      self.happened = @moment.to_edtf if @moment.valid?
    end

    def year_matches_date? = happened_year == year_of_date

    # On its own, so the memory doesn't read as edited.
    def match_year_to_date = update_columns(happened_year: year_of_date)

    def reload(*)
      super.tap { @moment = @moment_from_the_form = nil }
    end

    private

    def year_of_date = Moment.year_in(happened)

    def moment_from_the_form
      return if moment.valid?

      moment.errors.each { |error| errors.import(error, attribute: :"moment.#{error.attribute}") }
    end
  end
end
