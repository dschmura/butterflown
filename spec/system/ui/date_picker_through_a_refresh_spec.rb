require "rails_helper"

RSpec.describe "A date picker's calendar and its field", type: :system do
  def preview = "/rails/view_components/ui/date_picker_component/default"
  def popover = "[data-date-picker-target=popover][data-open=true]"
  def pressed_days = page.all("[aria-pressed=true]", visible: :all).map { |day| day["data-calendar-date-param"] }

  def type_a_date(text)
    find("[data-date-picker-target=input]").set(text)
    cdp_press("Tab")
  end

  def open_the_calendar
    find("[data-date-picker-target=trigger]").click
    expect(page).to have_css(popover)
  end

  it "opens on the month of a typed date, with that day pressed, and lets go of it when cleared" do
    visit preview
    type_a_date "03/14/2031"
    open_the_calendar

    expect(page).to have_css("[role=grid][aria-label='March 2031']")
    expect(pressed_days).to eq(%w[2031-03-14])

    type_a_date ""
    expect(pressed_days).to be_empty
  end

  it "opens with one click after a refresh closed it" do
    visit preview
    open_the_calendar

    refresh_this_page
    expect(page).to have_no_css(popover)

    open_the_calendar
    expect(page).to have_css("#{popover}:popover-open")
  end

  it "comes back closed after the Back button, and opens with one click" do
    visit preview
    open_the_calendar

    leave_and_come_back
    expect(page).to have_no_css(popover)
    expect(page).to have_css("[data-date-picker-target=trigger][aria-expanded=false]")

    open_the_calendar
    expect(page).to have_css("#{popover}:popover-open")
  end
end
