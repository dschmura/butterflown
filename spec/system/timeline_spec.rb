require "rails_helper"

RSpec.describe "A community's timeline", type: :system, community_members: true, taking_part: true do
  it "goes from the community's page to a year, on to a later one, and to those with no date" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    carnival(community, author)
    community_memory(community, author, title: "The spring regatta").update!(happened: "1995-05")
    community_memory(community, author, title: "Dinner on the hill")
    community_memory(community, author, title: "Snow in the yard").update!(happened: "2001")
    sign_in_via_form(member_in(community))
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.index.timeline")
    expect(page).to have_css("h2", text: "1987")
    expect(page).to have_css("h3", text: "Winter Carnival")
    expect_aaa_in_both_themes

    click_link "Later: 1995"
    expect(page).to have_css("h3", text: "The spring regatta")
    expect(page).to have_no_css("h3", text: "Winter Carnival")
    expect(page).to have_css("#timeline-year-heading:focus", text: "1995")

    within("[data-timeline-years]") { click_link "No date" }
    expect(page).to have_css("h3", text: "Dinner on the hill")
    expect_aaa_in_both_themes
  end
end
