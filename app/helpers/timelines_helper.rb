# Words and addresses for a community's timeline. See /docs/developer/browsing.
module TimelinesHelper
  def timeline_place(year) = year ? year.to_s : t("workspaces.timelines.show.undated")

  # To the year's own heading, past however many years are listed above it.
  def timeline_path_to(workspace, year)
    workspace_timeline_path(workspace, year: year || Workspaces::TimelinesController::UNDATED, anchor: "timeline-year-heading")
  end

  # Two years or fewer have no shape to show.
  def timeline_overview?(timeline) = timeline.years.size > 2

  # The nearest years with memories in them, either side of the one shown; those with no date come last.
  def timeline_neighbours(timeline, year)
    return [ timeline.years.keys.last, nil ] if year.nil?

    [ timeline.years.keys.reverse.find { |other| other < year }, timeline.years.keys.find { |other| other > year } ]
  end
end
