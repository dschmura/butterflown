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

  it "fits everything an admin has at the narrowest width it is shown, and gives way to the tabs below that" do
    community = lakeside
    sign_in_via_form(member_in(community, :admin))
    cdp_resize(1024, 700)
    visit workspace_path(community)

    ends = "document.querySelector('[data-community-nav] ul').getBoundingClientRect().right"
    starts = "document.querySelector('header a[href$=\"/search\"]').getBoundingClientRect().left"
    expect(page.evaluate_script("#{ends} <= #{starts}")).to be(true)
    expect(page).to have_link("Add a memory", href: new_workspace_memory_path(community))
    expect_aaa_in_both_themes

    cdp_resize(1000, 700)
    expect(page).to have_no_css("[data-community-nav]")
    expect(page).to have_css("[data-community-tabs]")
  end

  it "is tabs at the foot of a phone's screen, with sharing in the middle and the rest in the community's menu" do
    community = lakeside
    sign_in_via_form(member_in(community, :admin))
    cdp_resize(320, 640)
    visit workspace_path(community)
    dismiss_cookie_banner

    tabs = all("[data-community-tabs] a").map { |link| link.text.strip }
    expect(tabs).to eq([ "Memories", "Timeline", "Add a memory\nAdd", "Gallery", "People" ])
    expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
    expect(page.evaluate_script("Math.round(document.querySelector('[data-community-tabs]').getBoundingClientRect().bottom) === innerHeight")).to be(true)
    expect_aaa_in_both_themes(include: "[data-community-tabs]")

    within("[data-community-tabs]") { click_link "Gallery" }
    dismiss_cookie_banner
    expect(page).to have_css("[data-community-tabs] a[aria-current='page']", text: "Gallery")

    click_button "Lakeside School"
    within("#workspace-switcher-menu-mobile") { expect(page).to have_link("Settings") }
    click_link "Moderation"
    expect(page).to have_current_path(workspace_moderation_path(community))
    click_button "Lakeside School"
    expect(page).to have_css("#workspace-switcher-menu-mobile a[aria-current='page']", text: "Moderation")
  end

  it "leaves the way back to the tabs on a phone, so a page starts with its name" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit workspace_timeline_path(community)
    expect(page).to have_css("nav[aria-label='#{I18n.t("ui.breadcrumb.label")}']")

    cdp_resize(390, 844)

    [ workspace_timeline_path(community), workspace_gallery_path(community), workspace_people_path(community), workspace_search_path(community) ].each do |path|
      visit path
      expect(page).to have_css("[data-community-tabs]")
      expect(page).to have_css("main h1")
      expect(page).to have_no_css("nav[aria-label='#{I18n.t("ui.breadcrumb.label")}']")
    end
  end

  it "gives way to the save bar while someone writes, and leaves a very short screen to the page" do
    community = lakeside
    sign_in_via_form(member_in(community))
    cdp_resize(390, 780)
    visit new_workspace_memory_path(community)
    expect(page).to have_css("[data-save-bar]")
    expect(page).to have_no_css("[data-community-tabs]")
    cdp_resize(800, 780)
    expect(page).to have_no_css("[data-community-tabs]")

    cdp_resize(390, 780)
    visit workspace_path(community)
    expect(page).to have_css("[data-community-tabs]")
    cdp_resize(320, 256)
    expect(page.evaluate_script("getComputedStyle(document.querySelector('[data-community-tabs]')).position")).to eq("static")
  end

  it "searches from the header where there is room for a box, and leaves the search page its own" do
    community = lakeside
    member = member_in(community, :admin)
    carnival(community, member, body: "The pond froze early.")
    sign_in_via_form(member)
    cdp_resize(1440, 800)
    visit workspace_path(community)

    ends = "document.querySelector('[data-community-nav] ul').getBoundingClientRect().right"
    expect(page.evaluate_script("#{ends} <= document.querySelector('[data-community-search]').getBoundingClientRect().left")).to be(true)
    expect_aaa_in_both_themes
    within("[data-community-search]") do
      fill_in "Search memories", with: "pond"
      click_button "Search"
    end

    expect(page).to have_css("#search-results-heading", text: "pond")
    expect(page).to have_field("Search memories", with: "pond", count: 1)

    visit workspace_path(community)
    expect(page).to have_css("main a", text: "Find by tag")
    cdp_resize(1439, 800)
    visit workspace_path(community)
    expect(page).to have_no_css("[data-community-search]")
    expect(page).to have_css("header a", text: "Search")
    expect(page).to have_no_css("main a", text: "Find by tag")
  end

  it "leads the keyboard straight to the tabs, and marks the current one without colour" do
    community = lakeside
    sign_in_via_form(member_in(community))
    cdp_resize(800, 700)
    visit workspace_gallery_path(community)
    dismiss_cookie_banner

    cdp_press("Tab")
    cdp_press("Tab")
    expect(page).to have_css("a[href='#community-tabs']:focus")
    cdp_press("Enter")
    cdp_press("Tab")
    expect(page).to have_css("[data-community-tabs] a:focus", text: "Memories")

    page.driver.browser.page.command("Emulation.setEmulatedMedia", features: [ { name: "forced-colors", value: "active" } ])
    lines = page.evaluate_script("[...document.querySelectorAll('[data-community-tabs] li > a')].map((tab) => getComputedStyle(tab).borderTopColor)")
    page.driver.browser.page.command("Emulation.setEmulatedMedia", features: [])
    expect(lines.tally.values).to contain_exactly(1, 3)
  end

  it "keeps what the keyboard reaches on a phone clear of the tabs" do
    community = lakeside
    member = member_in(community)
    6.times { community_memory(community, member) }
    sign_in_via_form(member)
    cdp_resize(390, 700)
    visit workspace_path(community)
    dismiss_cookie_banner
    page.execute_script("document.querySelector('[data-memory-card] a').focus({ preventScroll: true })")

    bottoms = Array.new(5) do
      cdp_press("Tab")
      page.evaluate_script("[document.activeElement.getBoundingClientRect().bottom, document.querySelector('[data-community-tabs]').getBoundingClientRect().top]")
    end

    expect(bottoms).to all(satisfy { |focused, tabs| focused <= tabs })
  end
end
