# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Toast trigger component", type: :system do
  def pill = "#toast-pills > [role='status']"
  def button = "When is the tour?"
  def toast = "The tour starts on Monday"

  def expect_shown_pill
    expect(page).to have_css(pill, text: toast, count: 1)
  end

  it "shows the app's own toast from the keyboard, and focus stays on the button" do
    visit "/rails/view_components/ui/toast_trigger_component/default"
    expect(page).to have_no_text(toast)
    cdp_press("Tab")

    cdp_press("Enter")

    expect_shown_pill
    expect(page).to have_button(button, focused: true)
  end

  it "puts it in a live region that was there first" do
    visit "/rails/view_components/ui/toast_trigger_component/default"
    expect(page).to have_css("#toast-pills", exact_text: "", visible: :all)
    expect(page).to have_no_css("#toast-pills > *", visible: :all)
    expect(ax_property("#toast-pills", "live")).to eq("polite")

    click_button button

    expect_shown_pill
  end

  it "passes AAA in both themes with the toast showing" do
    visit "/rails/view_components/ui/toast_trigger_component/default"
    expect_aaa_in_both_themes(include: [ "body" ])

    click_button button

    expect_shown_pill
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  it "keeps the toast when the page refreshes itself" do
    visit "/rails/view_components/ui/toast_trigger_component/default"
    click_button button
    expect_shown_pill

    refresh_this_page

    expect_shown_pill
  end

  it "works with a region and markup of your own, and adds a copy each time" do
    visit "/rails/view_components/ui/toast_trigger_component/your_own_region"

    2.times { click_button "When does the ferry leave?" }

    expect(page).to have_css("#notes[role='status'] > p", text: "Every hour, on the hour", count: 2)
    expect_aaa_in_both_themes(include: [ "body" ])
  end
end
