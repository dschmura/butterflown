# Words and addresses for a community's timeline. See /docs/developer/browsing.
module TimelinesHelper
  def timeline_place(year) = year ? year.to_s : t("workspaces.timelines.show.undated")

  # To the year's own heading, past however many years are listed above it.
  def timeline_path_to(workspace, year)
    workspace_timeline_path(workspace, year: year || Workspaces::TimelinesController::UNDATED, anchor: "timeline-year-heading")
  end

  # A decade's share of the ruler, by how many of its years are drawn, so that every year is as wide as the next.
  DECADE_WIDTHS = %w[grow-1 grow-2 grow-3 grow-4 grow-5 grow-6 grow-7 grow-8 grow-9 grow-10].freeze

  # What a year on the ruler says when it is read out.
  def timeline_year_words(year, count)
    count ? "#{year}, #{count} #{t("workspaces.timelines.show.memories", count: count)}" : t("workspaces.timelines.show.year_without", year: year)
  end

  # In pixels: the fullest year's bar is 72 at most, and a single memory stays a short one.
  def timeline_bar_height(timeline, count)
    [ (count * [ 72.0 / timeline.years.values.max, 16 ].min).round, 6 ].max
  end

  # The nearest years with memories in them, either side of the one shown; those with no date come last.
  def timeline_neighbours(timeline, year)
    return [ timeline.years.keys.last, nil ] if year.nil?

    [ timeline.years.keys.reverse.find { |other| other < year }, timeline.years.keys.find { |other| other > year } ]
  end
end
