require "rails_helper"

RSpec.describe "A calendar while the page refreshes itself", type: :system do
  def month = find("[data-calendar-target=monthLabel]").text

  def days_that_disagree
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("button[data-calendar-date-param]")).filter((day) => {
        const [year, month, date] = day.dataset.calendarDateParam.split("-").map(Number)
        const name = new Date(year, month - 1, date).toLocaleDateString("default", { month: "long", day: "numeric", year: "numeric" })
        return day.textContent !== String(date) || day.ariaLabel !== name
      }).map((day) => day.outerHTML)
    JS
  end

  it "keeps the month the visitor turned to, with days and names that agree" do
    visit "/rails/view_components/ui/calendar_component/default"
    click_button "Next month"
    expect(month).to eq("July 2026")

    refresh_this_page

    expect(month).to eq("July 2026")
    expect(days_that_disagree).to be_empty
    click_button "Previous month"
    expect(page).to have_css("button[aria-pressed=true]", text: "15", count: 1)
  end

  it "moves focus from a day that becomes disabled to the button that leads back" do
    visit "/rails/view_components/ui/calendar_component/bounded"
    page.execute_script("document.querySelector('[data-calendar-date-param=\"2026-06-10\"]').focus()")

    find_button("Next month").execute_script("this.click()") # Safari doesn't focus a clicked button either

    expect(month).to eq("July 2026")
    expect(cdp_evaluate("document.activeElement.ariaLabel")).to eq("Previous month")
  end
end
