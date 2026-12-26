require "rails_helper"

RSpec.describe "A date picked in a calendar that a form sends", type: :system do
  def value_to_send = find("input[name='event[date]']", visible: :all).value
  def pressed_days = page.all("[aria-pressed=true]").map { |day| day["data-calendar-date-param"] }

  def server_shows(date)
    allow(UI::CalendarComponent).to receive(:new).and_wrap_original do |build, **options|
      build.call(**options, name: "event[date]", selected: Date.parse(date))
    end
  end

  def pick_the_twentieth
    server_shows "2026-06-15"
    visit "/rails/view_components/ui/calendar_component/default"
    find("[data-calendar-date-param='2026-06-20']").click
    expect(value_to_send).to eq("2026-06-20")
  end

  it "stays when the page refreshes itself" do
    pick_the_twentieth

    2.times { refresh_this_page }

    expect(value_to_send).to eq("2026-06-20")
    expect(pressed_days).to eq(%w[2026-06-20])
  end

  it "gives way to the server's date once its form has been sent" do
    pick_the_twentieth
    save_slowly "input[name='event[date]']"

    refresh_this_page

    expect(value_to_send).to eq("2026-06-15")
  end

  it "stays when it was picked while the form was saving another" do
    pick_the_twentieth
    save_slowly("input[name='event[date]']") { find("[data-calendar-date-param='2026-06-25']").click }

    server_shows "2026-06-20"
    refresh_this_page

    expect(value_to_send).to eq("2026-06-25")
    expect(pressed_days).to eq(%w[2026-06-25])
  end

  it "stays when the save was refused, after the page shows the server's date again" do
    pick_the_twentieth
    save_slowly "input[name='event[date]']", status: 422

    %w[2026-06-20 2026-06-15].each do |date|
      server_shows date
      refresh_this_page
    end

    expect(value_to_send).to eq("2026-06-20")
    expect(pressed_days).to eq(%w[2026-06-20])
  end
end
