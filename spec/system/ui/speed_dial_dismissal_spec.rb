require "rails_helper"

RSpec.describe "Leaving an open speed dial from the keyboard", type: :system do
  def panel = "[data-speed-dial-target=panel]"
  def button = find("[data-speed-dial-target=fab]")

  def open_with_focus_on_an_action
    visit "/rails/view_components/ui/speed_dial_component/default"
    page.execute_script("document.body.insertAdjacentHTML('beforeend', '<button class=btn-primary>Elsewhere</button>')")
    button.execute_script("this.focus()")
    cdp_press("Enter")
    expect(page).to have_css(panel)
    find_link("New document").execute_script("this.focus()")
  end

  def expect_it_closed
    expect(page).to have_no_css(panel)
    expect(button["aria-expanded"]).to eq("false")
  end

  it "Escape closes it and gives focus back to its button" do
    open_with_focus_on_an_action

    cdp_press("Escape")

    expect_it_closed
    expect(cdp_evaluate("document.activeElement.dataset.speedDialTarget")).to eq("fab")
  end

  it "closes when focus moves on" do
    open_with_focus_on_an_action

    cdp_press("Tab") until focused_text == "Elsewhere"

    expect_it_closed
  end
end
