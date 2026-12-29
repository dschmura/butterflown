require "rails_helper"

RSpec.describe "A community's top bar", type: :system, community_members: true, taking_part: true do
  it "goes between the community's pages, and to its settings from the menu under its name" do
    community = lakeside
    sign_in_via_form(member_in(community, :admin))
    visit workspace_path(community)

    within("[data-community-nav]") { click_link "Gallery" }
    expect(page).to have_css("h1", text: "Gallery")
    expect(page).to have_css("[data-community-nav] a[aria-current='page']", text: "Gallery")

    click_button "Lakeside School"
    click_link "Settings"
    expect(page).to have_css("aside a[aria-current='page']", text: "Settings")
  end

  it "fits everything an admin has at the narrowest width it is shown, and gives way to the strip below that" do
    community = lakeside
    sign_in_via_form(member_in(community, :admin))
    cdp_resize(1024, 700)
    visit workspace_path(community)

    ends = "document.querySelector('[data-community-nav] ul').getBoundingClientRect().right"
    starts = "document.querySelector('header a[href$=\"/browse\"]').getBoundingClientRect().left"
    expect(page.evaluate_script("#{ends} <= #{starts}")).to be(true)
    expect(page).to have_link("Share a memory", href: new_workspace_memory_path(community), minimum: 2)
    expect_aaa_in_both_themes

    cdp_resize(1000, 700)
    expect(page).to have_no_css("[data-community-nav]")
    expect(page).to have_css("nav[aria-labelledby='section-nav-strip-heading'] a", text: "Settings")
  end
end
