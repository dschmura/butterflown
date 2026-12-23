require "rails_helper"

RSpec.describe "A time picker after a refresh and after the Back button", type: :system do
  def panel = "[data-timepicker-target=popover]"
  def open_it = find("[data-timepicker-target=trigger]").click

  it "opens with one click after a refresh closed it" do
    visit "/rails/view_components/ui/timepicker_component/default"
    open_it
    expect_panel_open_on_top panel

    refresh_this_page

    expect_panel_closed panel
    open_it
    expect_panel_open_on_top panel
  end

  it "comes back closed, and opens with one click" do
    visit "/rails/view_components/ui/timepicker_component/default"
    open_it
    expect_panel_open_on_top panel

    leave_and_come_back

    expect_panel_closed panel
    open_it
    expect_panel_open_on_top panel
  end
end
