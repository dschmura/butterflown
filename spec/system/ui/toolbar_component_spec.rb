# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Toolbar component", type: :system do
  def enter(scenario)
    visit "/rails/view_components/ui/toolbar_component/#{scenario}"
    expect(page).to have_css("[role='toolbar'] [tabindex='0']", count: 1)
    cdp_press("Tab")
  end

  { "default" => "Formatting", "with_text_box" => "Photo list", "vertical" => "Drawing tools" }.each do |scenario, name|
    it "#{scenario} passes AAA in both themes and is announced as a named toolbar" do
      visit "/rails/view_components/ui/toolbar_component/#{scenario}"

      expect(page).to have_css("[role='toolbar'] [tabindex='0']", count: 1)
      expect([ ax_role("[role=toolbar]"), ax_name("[role=toolbar]") ]).to eq([ "toolbar", name ])
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end

  # Nothing else on the page takes focus: the first Tab leaves, Shift and Tab goes to the page, and Tab enters again.
  it "is one Tab stop, and Tab comes back to the control you left" do
    enter("default")

    expect(focused_text).to eq("Bold")
    expect(focused_text_after("ArrowRight", "Tab")).not_to include("Underline")
    expect(focused_text_after("Shift+Tab", "Tab").last).to eq("Italic")
  end

  it "moves with Left and Right and wraps, and Home and End go to the ends" do
    enter("default")

    expect(focused_text_after("ArrowRight", "ArrowRight", "ArrowRight", "ArrowRight")).to eq(%w[Italic Underline Clear Bold])
    expect(focused_text_after("ArrowLeft", "Home", "End")).to eq(%w[Clear Bold Clear])
  end

  it "still presses the control that has focus" do
    enter("default")
    cdp_press("ArrowRight")

    cdp_press("Space")

    expect(page).to have_css("button[aria-pressed='true']", exact_text: "Italic")
    expect(focused_text).to eq("Italic")
  end

  it "uses Up and Down in a column, and leaves Left and Right alone" do
    enter("vertical")

    expect(focused_text_after("ArrowDown", "ArrowUp", "ArrowRight", "ArrowLeft")).to eq(%w[Eraser Pen Pen Pen])
  end

  it "moves the cursor inside a text box, leaves it at its edge, and passes a disabled button" do
    enter("with_text_box")
    cdp_press("ArrowRight")
    expect(page).to have_field("Search photos", focused: true)

    page.execute_script("document.activeElement.setSelectionRange(5, 5)")
    cdp_press("ArrowRight")
    expect(page).to have_field("Search photos", focused: true)
    expect(cdp_evaluate("document.activeElement.selectionStart")).to eq(6)

    expect(focused_text_after("ArrowRight")).to eq([ "Delete" ])
  end

  it "keeps focus and its one stop when the page refreshes itself" do
    enter("default")
    cdp_press("ArrowRight")

    refresh_this_page

    expect(focused_text).to eq("Italic")
    expect(page).to have_css("[role='toolbar'] [tabindex='0']", count: 1, exact_text: "Italic")
  end
end
