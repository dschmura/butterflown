require "rails_helper"

RSpec.describe "A hover card after the Back button", type: :system do
  it "comes back closed, and opens again on hover" do
    visit "/rails/view_components/ui/hover_card_component/basic"
    find_link("@dave").hover
    expect(page).to have_css("[data-controller=floating][data-state=open]")

    leave_and_come_back

    expect(page).to have_css("[data-controller=floating][data-state=closed]")
    find_link("@dave").hover
    expect(page).to have_css("[data-controller=floating][data-state=open]")
  end
end
