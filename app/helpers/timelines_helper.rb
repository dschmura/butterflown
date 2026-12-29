# Words and addresses for a community's timeline. See /docs/developer/browsing.
module TimelinesHelper
  def timeline_place(year) = year ? year.to_s : t("workspaces.timelines.show.undated")

  # To the year's own heading, past however many years are listed above it.
  def timeline_path_to(workspace, year)
    workspace_timeline_path(workspace, year: year || Workspaces::TimelinesController::UNDATED, anchor: "timeline-year-heading")
  end

  # What a row's link adds for a screen reader: when it happened, else when it was shared, and by whom unless its name says so or nobody else can see it.
  def timeline_entry_context(entry, name_says_who:)
    happened = entry.description&.happened unless entry.warning.present?
    shared_by = t("workspaces.timelines.show.shared_by", credit: credit_label(entry.memory.credit)) unless name_says_who || entry.memory.visibility == "only_me"
    shared_on = l(viewer_day(entry.memory.created_at), format: :long) unless happened

    [ happened, shared_by, shared_on ].compact.map { ", #{it}" }.join
  end

  # Two years or fewer have no shape to show.
  def timeline_overview?(timeline) = timeline.years.size > 2

  # The nearest years with memories in them, either side of the one shown; those with no date come last.
  def timeline_neighbours(timeline, year)
    return [ timeline.years.keys.last, nil ] if year.nil?

    [ timeline.years.keys.reverse.find { |other| other < year }, timeline.years.keys.find { |other| other > year } ]
  end
end
