require "rails_helper"

RSpec.describe "Menus from the keyboard and near the window's edge", type: :system do
  def region = find("[data-menu-target=trigger]")

  def corners_of(selector)
    find(selector).evaluate_script("(({ left, top, right, bottom }) => [ left, top, right, bottom ])(this.getBoundingClientRect())")
  end

  it "Space follows a link in the user menu" do
    sign_in_via_cookie(create(:user))
    visit new_session_path
    click_button "user-menu-button"
    expect(page).to have_css("#user-menu")
    cdp_press("End")
    cdp_press("ArrowUp")
    expect(focused_text).to eq(I18n.t("navigation.all_workspaces"))

    cdp_press("Space")

    expect(page).to have_current_path(workspaces_path)
  end

  %w[Enter Space ArrowDown ArrowUp Shift+F10].each do |key|
    it "#{key} opens a context menu at its region" do
      visit "/rails/view_components/ui/context_menu_component/basic"
      region.execute_script("this.focus()")

      cdp_press(key)

      expect(page).to have_css("[role=menu]")
      left, top, = corners_of("[role=menu]")
      region_left, _, _, region_bottom = corners_of("[data-menu-target=trigger]")
      expect([ left, top ]).to match([ be_within(1).of(region_left), be_within(1).of(region_bottom) ])
      expect(focused_text).to eq(key == "ArrowUp" ? "Open docs" : "Edit")
    end
  end

  it "a right-click by the window's edge opens the menu inside the window" do
    visit "/rails/view_components/ui/context_menu_component/basic"
    region.execute_script("Object.assign(this.style, { position: 'fixed', right: 0, bottom: 0 })")

    cdp_browser.mouse.click(x: 1390, y: 1390, button: :right)

    expect(page).to have_css("[role=menu]")
    left, top, right, bottom = corners_of("[role=menu]")
    expect([ left, top ]).to all(be >= 0)
    expect([ right, bottom ]).to all(be <= 1400)
  end
end
