# frozen_string_literal: true

require "rails_helper"

# Preview-host WCAG 2.2 AAA proof for the calendar component (scoped to its visible root;
# axe skips any hidden popover by design). No color-contrast exclude.
RSpec.describe "Calendar component accessibility", type: :system do
  def day(iso) = find("button[data-calendar-date-param='#{iso}']")

  def turn_to(label, month)
    click_button label
    expect(page).to have_css("[role='grid'][aria-label='#{month}']")
  end

  def enabled_days
    all("button[data-calendar-date-param]:enabled").map { |button| button["data-calendar-date-param"] }
  end

  # The weekday each column's header names, against the weekday its dates fall on.
  def days_under_the_wrong_weekday
    headers = all("[role='columnheader'] abbr").map { |header| header[:title] }
    all("button[data-calendar-date-param]").map { |button| Date.iso8601(button["data-calendar-date-param"]) }
      .each_with_index.reject { |date, index| date.strftime("%A") == headers[index % 7] }
  end

  it "default passes AAA in both themes" do
    visit "/rails/view_components/ui/calendar_component/default"

    expect(page).to have_css("[role='grid']")

    scope = [ "[role='grid']" ]
    expect_aaa_in_both_themes(include: scope)
  end

  it "keeps dates under their weekday when the week starts on Monday" do
    visit "/rails/view_components/ui/calendar_component/monday_start"
    turn_to "Next month", "July 2026"

    expect(page).to have_css("button[data-calendar-date-param]", count: 42)
    expect(days_under_the_wrong_weekday).to be_empty
  end

  it "disables the days outside the bounds in every month" do
    visit "/rails/view_components/ui/calendar_component/bounded"
    turn_to "Next month", "July 2026"
    expect(enabled_days).to be_empty

    turn_to "Previous month", "June 2026"
    expect(enabled_days.minmax).to eq(%w[2026-06-05 2026-06-20])
  end

  it "moves the selected colour with the date" do
    visit "/rails/view_components/ui/calendar_component/default"
    selected_colour = day("2026-06-15").style("background-color")
    plain_colour = day("2026-06-10").style("background-color")

    turn_to "Next month", "July 2026"
    turn_to "Previous month", "June 2026"
    day("2026-06-20").click
    find("[data-calendar-target='monthLabel']").hover

    expect(day("2026-06-20")).to match_style(selected_colour)
    expect(day("2026-06-15")).to match_style(plain_colour)
  end
end
