require "rails_helper"

RSpec.describe "Menus from the keyboard and near the window's edge", type: :system do
  def region = find("[data-menu-target=trigger]")

  def corners_of(selector)
    find(selector).evaluate_script("(({ left, top, right, bottom }) => [ left, top, right, bottom ])(this.getBoundingClientRect())")
  end

  def open_the_menu_of(component)
    if component == "context_menu"
      region.right_click
    else
      first("[data-menu-target=trigger]").click
    end
    expect(page).to have_css("[role=menu]")
  end

  # Copies the menu's first item until the menu is longer than the window.
  def lengthen(menu)
    find(menu, visible: :all, match: :first).execute_script(<<~JS)
      const first = this.querySelector(":scope > [role=menuitem]")
      for (let number = 1; number <= 14; number++) {
        const copy = first.cloneNode(true)
        copy.textContent = `More ${number}`
        this.append(copy)
      }
    JS
  end

  def expect_the_last_item_inside(height)
    cdp_press("End")
    expect(focused_text).to eq("More 14")
    top, bottom = cdp_evaluate("(({ top, bottom }) => [ top, bottom ])(document.activeElement.getBoundingClientRect())")
    expect(top).to be >= 0
    expect(bottom).to be <= height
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

  %w[dropdown_menu context_menu menubar].each do |component|
    it "the items of a #{component} are 44px high" do
      visit "/rails/view_components/ui/#{component}_component/basic"
      open_the_menu_of component

      heights = page.all("[role=menuitem]", minimum: 4).map { |item| item.evaluate_script("this.offsetHeight") }

      expect(heights).to all(be >= 44)
    end

    it "a long #{component} scrolls inside a short window" do
      with_viewport(ResponsiveViewport::PHONE, 400) do
        visit "/rails/view_components/ui/#{component}_component/basic"
        lengthen "[role=menu]"
        open_the_menu_of component

        expect_the_last_item_inside 400
      end
    end
  end

  it "a long submenu scrolls inside a short window" do
    with_viewport(ResponsiveViewport::TABLET, 400) do
      visit "/rails/view_components/ui/dropdown_menu_component/submenus"
      lengthen "[data-submenu-target=panel]"
      open_the_menu_of "dropdown_menu"
      cdp_press("ArrowDown")
      cdp_press("ArrowRight")
      expect(focused_text).to eq("Email")

      expect_the_last_item_inside 400
    end
  end
end
