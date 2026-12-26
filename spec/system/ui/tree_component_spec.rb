# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Tree component", type: :system do
  def rows = page.all("[role='treeitem']").map(&:text)
  def row(name) = find("[role='treeitem']", exact_text: name)

  def enter(scenario)
    visit "/rails/view_components/ui/tree_component/#{scenario}"
    expect(page).to have_css("[role='tree'] [tabindex='0']", count: 1)
    cdp_press("Tab")
  end

  %w[default links items_with_their_own_page].each do |scenario|
    it "#{scenario} passes AAA in both themes, with everything open too" do
      enter(scenario)
      expect_aaa_in_both_themes(include: [ "body" ])

      cdp_press("Home")
      cdp_press("*")

      expect(page).to have_no_css("[role='tree'] > li > [aria-expanded='false']")
      expect(page).to have_css("[role='treeitem'][aria-level='3']", visible: :all)
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end

  it "starts closed, and says so with each item's level and place" do
    enter("default")

    expect(rows).to eq(%w[Events Logos])
    expect(ax_role("[role=treeitem]")).to eq("treeitem")
    expect(ax_name("[role=treeitem]")).to eq("Events")
    expect(ax_property("[role=treeitem]", "expanded")).to be(false)
    expect(ax_property("[role=treeitem]", "level")).to eq(1)
  end

  it "opens and goes in with Right, and goes out and closes with Left" do
    enter("default")

    expect(focused_text_after("ArrowRight")).to eq([ "Events" ])
    expect(rows).to eq([ "Events", "Spring fair", "Open day", "Logos" ])
    expect(focused_text_after("ArrowRight", "ArrowLeft", "ArrowLeft")).to eq([ "Spring fair", "Events", "Events" ])
    expect(rows).to eq(%w[Events Logos])
  end

  it "walks the open rows with Up and Down, and Home and End go to the ends" do
    enter("default")
    cdp_press("ArrowRight")

    expect(focused_text_after("ArrowDown", "ArrowDown", "ArrowDown", "ArrowDown")).to eq([ "Spring fair", "Open day", "Logos", "Logos" ])
    expect(focused_text_after("ArrowUp", "Home", "End")).to eq([ "Open day", "Events", "Logos" ])
  end

  it "goes to the row whose name someone types" do
    enter("default")
    cdp_press("ArrowRight")

    cdp_browser.keyboard.type("open d")

    expect(focused_text).to eq("Open day")
  end

  # Nothing else on the page takes focus: the first Tab leaves, Shift and Tab goes to the page, and Tab enters again.
  it "is one Tab stop, and Tab comes back to the row you left" do
    enter("default")

    expect(focused_text).to eq("Events")
    expect(focused_text_after("ArrowRight", "ArrowDown")).to eq([ "Events", "Spring fair" ])
    expect(focused_text_after("Tab")).not_to include("Open day")
    expect(focused_text_after("Shift+Tab", "Tab").last).to eq("Spring fair")
  end

  it "opens with a click, Enter and Space" do
    enter("default")

    row("Events").click
    expect(page).to have_css("[role='treeitem']", exact_text: "Open day")

    cdp_press("Enter")
    expect(page).to have_no_css("[role='treeitem']", exact_text: "Open day")

    cdp_press("Space")
    expect(page).to have_css("[role='treeitem']", exact_text: "Open day")
  end

  it "goes to the current page first, and Enter follows a link" do
    enter("links")
    expect(focused_text).to eq("On a server")
    expect(rows).to eq([ "Getting started", "Install", "On a laptop", "On a server", "First steps", "Running it" ])

    cdp_press("ArrowUp")
    cdp_press("Enter")

    expect(page).to have_current_path(/#laptop\z/, url: true)
  end

  it "keeps what is open, and where you are, when the page refreshes itself" do
    enter("default")
    cdp_press("ArrowRight")
    cdp_press("ArrowRight")
    expect(focused_text).to eq("Spring fair")

    refresh_this_page

    expect(rows).to eq([ "Events", "Spring fair", "Open day", "Logos" ])
    expect(focused_text).to eq("Spring fair")
    expect(page).to have_css("[role='tree'] [tabindex='0']", count: 1, exact_text: "Spring fair")
  end
end
