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

  def open_a_dialog_in_the_flyout
    expect(page).to have_css(flyout)
    page.execute_script(<<~JS, flyout)
      const flyout = document.querySelector(arguments[0])
      flyout.insertAdjacentHTML("beforeend", "<dialog aria-label='Notice'><button>Got it</button></dialog>")
      flyout.querySelector("dialog").showModal()
    JS
    expect(page).to have_button("Got it")
  end

  def remove_the_dialog = page.execute_script("document.querySelector('dialog').remove()")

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

  it "closes when the mouse moves away after a dialog in it was removed" do
    visit "/rails/view_components/ui/navigation_menu_component/default"
    find_button("Products").hover
    open_a_dialog_in_the_flyout
    find_button("Got it").hover

    remove_the_dialog
    cdp_browser.mouse.move(x: 1100, y: 1000)

    expect_it_closed
  end

  it "closes when focus moves away after a dialog in it was removed" do
    visit "/rails/view_components/ui/navigation_menu_component/default"
    page.execute_script("document.body.insertAdjacentHTML('beforeend', '<button class=btn-primary>Elsewhere</button>')")
    find_button("Products").execute_script("this.focus()")
    cdp_press("Enter")
    open_a_dialog_in_the_flyout

    remove_the_dialog
    find_button("Elsewhere").execute_script("this.focus()")

    expect_it_closed
  end

  # Without CSS anchor positioning, closing the flyout can move the page while the mouse button is down.
  it "takes the first click below it when closing it moves the page" do
    visit "/rails/view_components/ui/navigation_menu_component/default"
    page.execute_script(<<~JS, flyout)
      Object.assign(document.querySelector(arguments[0]).style, { position: "static" })
      document.body.insertAdjacentHTML("beforeend", "<button class=btn-primary>Below</button>")
      document.body.lastElementChild.addEventListener("click", ({ target }) => { target.textContent = "Clicked" })
    JS
    button.execute_script("this.focus()")
    cdp_press("Enter")
    expect(page).to have_css(flyout)

    click_button "Below"

    expect(page).to have_button("Clicked")
    expect_it_closed
  end
end
