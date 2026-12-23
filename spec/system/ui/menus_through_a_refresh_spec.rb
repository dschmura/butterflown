require "rails_helper"

RSpec.describe "Menus after a refresh and after the Back button", type: :system do
  def open_menu = "[role=menu]:not([hidden])"

  %w[dropdown_menu context_menu menubar].each do |component|
    it "opens a #{component} in one go after either" do
      visit "/rails/view_components/ui/#{component}_component/basic"
      open_it = -> { find("[aria-haspopup]", match: :first).public_send(component == "context_menu" ? :right_click : :click) }

      open_it.call
      expect(page).to have_css(open_menu)
      refresh_this_page
      expect(page).to have_no_css(open_menu)
      expect(page).to have_css("[aria-haspopup][aria-expanded=false]", match: :first)

      open_it.call
      expect(page).to have_css(open_menu)
      leave_and_come_back
      expect(page).to have_no_css(open_menu)
      expect(page).to have_no_css("[aria-expanded=true]")

      open_it.call
      expect(page).to have_css(open_menu)
      expect(on_top?(open_menu)).to be(true)
    end
  end

  it "brings a submenu back closed, and one click opens it on top" do
    visit "/rails/view_components/ui/dropdown_menu_component/submenus"
    open_both = lambda do
      click_button "Actions"
      find("[data-submenu-target=trigger]").execute_script("this.click()")
      expect(page).to have_css("[data-submenu-target=panel]", text: "Copy link")
    end

    open_both.call
    leave_and_come_back

    expect(page).to have_css("[data-submenu-target=trigger][aria-expanded=false]", visible: :all)
    expect(page).to have_css("[data-submenu-target=panel][hidden]", visible: :all)
    open_both.call
    expect(on_top?("[data-submenu-target=panel]")).to be(true)
  end
end
