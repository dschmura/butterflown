require "rails_helper"

RSpec.describe "A menubar while the page refreshes itself", type: :system do
  def tab_stops = page.all("[role=menubar] button[tabindex='0']").map(&:text)

  it "stays one stop in the tab order" do
    visit "/rails/view_components/ui/menubar_component/basic"
    expect(tab_stops).to eq(%w[File])

    refresh_this_page

    expect(tab_stops).to eq(%w[File])
    cdp_press("Tab")
    expect(cdp_evaluate("document.activeElement.textContent.trim()")).to eq("File")
  end
end
