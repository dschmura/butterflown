require "rails_helper"

RSpec.describe "Leaving a time picker from the keyboard", type: :system do
  def open_panel = "[data-timepicker-target=popover][data-open=true]"

  def open_from_the_keyboard
    visit "/rails/view_components/ui/timepicker_component/default"
    page.execute_script("document.querySelector('[data-controller~=timepicker]').insertAdjacentHTML('afterend', '<a href=\"#next\">Next</a>')")
    tab_until_focused "[data-timepicker-target=trigger]"
    cdp_press("Enter")
    expect(page).to have_css(open_panel)
  end

  it "closes with Escape and returns focus to its button" do
    open_from_the_keyboard
    tab_until_focused "[role=spinbutton]"

    cdp_press("Escape")

    expect(page).to have_no_css(open_panel)
    expect(cdp_evaluate("document.activeElement.matches('[data-timepicker-target=trigger]')")).to be(true)
  end

  it "closes when Tab leaves it" do
    open_from_the_keyboard

    tab_until_focused "a[href='#next']"

    expect(page).to have_no_css(open_panel)
  end

  it "does not call the page behind it closed off" do
    open_from_the_keyboard

    expect(page).to have_css("[role=dialog]:not([aria-modal])")
  end
end
