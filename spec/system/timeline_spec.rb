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

  it "keeps the years in one row on a phone, with the one shown in sight" do
    community = lakeside
    author = member_in(community)
    (1980..1994).each { |year| community_memory(community, author).update!(happened: year.to_s) }
    sign_in_via_form(member_in(community))
    cdp_resize(390, 844)

    visit workspace_timeline_path(community, year: "1993")

    expect(page).to have_css("[data-timeline-years] a[aria-current='page']", text: "1993")
    expect(page).to have_no_css("[data-timeline-overview]")
    rows, left, right = page.evaluate_script(<<~JS)
      (() => {
        const links = [...document.querySelectorAll("[data-timeline-years] a")].map((link) => link.getBoundingClientRect())
        const shown = document.querySelector("[data-timeline-years] a[aria-current='page']").getBoundingClientRect()
        return [new Set(links.map((link) => link.top)).size, shown.left, shown.right]
      })()
    JS
    expect(rows).to eq(1)
    expect(left).to be >= 0
    expect(right).to be <= 390
    expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
    expect_aaa_in_both_themes
  end
end
