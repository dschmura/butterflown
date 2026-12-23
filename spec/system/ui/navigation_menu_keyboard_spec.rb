require "rails_helper"

RSpec.describe "A navigation menu's flyout", type: :system do
  def flyout = "[data-navigation-menu-target=content]"
  def button = find_button("Products")

  def visit_with_the_button_focused
    visit "/rails/view_components/ui/navigation_menu_component/default"
    button.execute_script("this.focus()")
  end

  def expect_it_open_on_top
    expect(page).to have_css("button[aria-expanded=true]", text: "Products")
    expect(page).to have_css("#{flyout}:popover-open")
    expect(on_top?(flyout)).to be(true)
  end

  def expect_it_closed
    expect(page).to have_no_css(flyout)
    expect(page).to have_css("button[aria-expanded=false]", text: "Products")
  end

  %w[Enter Space].each do |key|
    it "opens and closes with #{key}, and Tab goes into its links" do
      visit_with_the_button_focused

      cdp_press(key)
      expect_it_open_on_top
      cdp_press("Tab")
      expect(focused_text).to start_with("Analytics")

      button.execute_script("this.focus()")
      cdp_press(key)
      expect_it_closed
    end
  end

  it "closes with Escape and gives focus back to its button" do
    visit_with_the_button_focused
    cdp_press("Enter")
    cdp_press("Tab")

    cdp_press("Escape")

    expect_it_closed
    expect(focused_text).to eq("Products")
  end

  it "closes when focus moves on" do
    visit_with_the_button_focused
    cdp_press("Enter")
    expect_it_open_on_top

    cdp_press("Shift+Tab")

    expect_it_closed
  end

  it "still opens on hover, and a click then leaves it open" do
    visit "/rails/view_components/ui/navigation_menu_component/default"

    button.hover
    expect_it_open_on_top
    button.click
    expect_it_open_on_top
  end

  it "comes back closed after the Back button, and opens in one go" do
    visit_with_the_button_focused
    cdp_press("Enter")
    expect_it_open_on_top

    leave_and_come_back

    expect_it_closed
    button.execute_script("this.focus()")
    cdp_press("Enter")
    expect_it_open_on_top
  end

  it "passes AAA in both themes while open" do
    visit_with_the_button_focused
    cdp_press("Enter")
    expect_it_open_on_top

    expect_aaa_in_both_themes(include: [ "nav" ])
  end
end
