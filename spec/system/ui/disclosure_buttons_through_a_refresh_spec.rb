require "rails_helper"

RSpec.describe "The navbar and speed dial buttons while the page refreshes itself", type: :system do
  # A page that keeps attributes the browser changed: the panel is swapped for a closed one, its button stays.
  def keep_the_attributes_the_browser_changed
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-morph-attribute", (event) => {
        if (event.detail.attributeName === "aria-expanded") event.preventDefault()
      })
    JS
  end

  def expect_the_button_to_say_closed(button, panel)
    find(button).click
    expect(page).to have_css("#{button}[aria-expanded=true]")
    expect(page).to have_css(panel)
    keep_the_attributes_the_browser_changed

    refresh_this_page

    expect(page).to have_no_css(panel)
    expect(page).to have_css("#{button}[aria-expanded=false]")
  end

  it "says the phone menu is closed" do
    visit "/rails/view_components/ui/navbar_component/basic"
    page.current_window.resize_to(375, 800)

    expect_the_button_to_say_closed "[data-navbar-target=toggle]", "[data-navbar-target=menu]"
  end

  it "says the speed dial's actions are closed" do
    visit "/rails/view_components/ui/speed_dial_component/default"

    expect_the_button_to_say_closed "[data-speed-dial-target=fab]", "[data-speed-dial-target=panel]"
  end
end
