require "rails_helper"

RSpec.describe "Leaving an open mega menu from the keyboard", type: :system do
  def open_and_go_to_the_first_link
    visit "/rails/view_components/ui/mega_menu_component/default"
    page.execute_script("document.body.insertAdjacentHTML('beforeend', '<button class=btn-primary>Elsewhere</button>')")
    find_button("Products").execute_script("this.focus()")
    cdp_press("Enter")
    expect(page).to have_link("Changelog")
    cdp_press("Tab")
    expect(focused_text).to start_with("Overview")
  end

  it "Escape closes it and gives focus back to its button" do
    open_and_go_to_the_first_link

    cdp_press("Escape")

    expect(page).to have_no_link("Changelog")
    expect(page).to have_css("button[aria-expanded=false]", text: "Products")
    expect(focused_text).to eq("Products")
  end

  it "tabbing out closes it" do
    open_and_go_to_the_first_link

    5.times { cdp_press("Tab") }
    expect(focused_text).to eq("Changelog")
    expect(page).to have_link("Changelog")
    cdp_press("Tab")

    expect(focused_text).to eq("Elsewhere")
    expect(page).to have_no_link("Changelog")
  end

  it "a click on text in the panel leaves it open" do
    open_and_go_to_the_first_link

    find("p", text: "Platform").click

    expect(page).to have_link("Changelog")
  end
end
