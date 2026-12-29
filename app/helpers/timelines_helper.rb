# Words and addresses for a community's timeline. See /docs/developer/browsing.
module TimelinesHelper
  def timeline_place(year) = year ? year.to_s : t("workspaces.timelines.show.undated")

  def timeline_path_to(workspace, year) = workspace_timeline_path(workspace, year: year || Workspaces::TimelinesController::UNDATED)

  # The nearest years with memories in them, either side of the one shown; those with no date come last.
  def timeline_neighbours(timeline, year)
    return [ timeline.years.keys.last, nil ] if year.nil?

    [ timeline.years.keys.reverse.find { |other| other < year }, timeline.years.keys.find { |other| other > year } ]
  end
end
