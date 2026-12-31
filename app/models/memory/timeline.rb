class Memory
  # A community's memories by the year they happened, as one viewer sees them. One whose date is kept from them is
  # among those with none. See /docs/developer/browsing.
  class Timeline
    YEARS_BEFORE = 2
    FEWEST_DRAWN = 20
    LONGEST_GAP = 80

    def initialize(community, viewer:)
      @community = community
      @viewer = viewer
    end

    # Each year with something in it, the earliest first, and how many memories that is.
    def years = @years ||= memories.happening_in(1000.., viewer: @viewer).group(:happened_year).order(:happened_year).count

    # How many of each year's only the viewer can see.
    def unshared = @unshared ||= memories.happening_in(1000.., viewer: @viewer).where(visibility: "only_me").group(:happened_year).count

    # The years a ruler of them shows, the empty ones too: from a little before the first, to now. Of a gap longer
    # than any lifetime here, which is most likely a mistyped year, only the ends.
    def drawn_years
      return [] if years.empty?

      last = [ years.keys.last, Date.current.year ].max
      first = [ years.keys.first - YEARS_BEFORE, last - FEWEST_DRAWN + 1 ].min
      [ first, *years.keys, last ].uniq.each_cons(2).flat_map { |from, to| gap_between(from, to) }.push(last)
    end

    # The earliest of those that tie, or nil with none.
    def fullest_year = years.key(years.values.max)

    def undated_count = @undated_count ||= memories.undated_for(@viewer).count

    def empty? = years.empty? && undated_count.zero?

    # The ids of a year's memories in the order they happened, or of those with no date, the newest first. The date
    # is encrypted, so the order within a year is worked out here.
    def ids_in(year)
      return memories.undated_for(@viewer).order(created_at: :desc, id: :desc).ids if year.nil?

      memories.happening_in(year, viewer: @viewer).pluck(:id, :happened)
        .sort_by { |id, happened| [ *Moment.parse(happened).place_in_year, id ] }.map(&:first)
    end

    def find(ids) = memories.where(id: ids).includes(:author, workspace: :memberships).in_order_of(:id, ids)

    private

    # From the first year up to, not including, the second.
    def gap_between(from, to)
      to - from > LONGEST_GAP ? [ from, from + 1, from + 2, to - 2, to - 1 ] : (from...to).to_a
    end

    def memories = Memory.visible_to(@viewer).hiding_authors_blocked_by(@viewer).where(workspace: @community)
  end
end
