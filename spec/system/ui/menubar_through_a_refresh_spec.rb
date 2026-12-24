require "rails_helper"

RSpec.describe "A menubar while Turbo changes the page", type: :system do
  def tab_stops = page.all("[role=menubar] button[tabindex='0']").map(&:text)

  def stream(action, html = "")
    page.execute_script(<<~JS, action, html)
      const [ action, html ] = arguments
      Turbo.renderStreamMessage(`<turbo-stream action="${action}" targets="[role=menubar] > div:first-child"><template>${html}</template></turbo-stream>`)
    JS
  end

  def visit_a_menubar
    visit "/rails/view_components/ui/menubar_component/basic"
    expect(tab_stops).to eq(%w[File])
  end

  it "stays one stop in the tab order after a refresh" do
    visit "/rails/view_components/ui/menubar_component/basic"
    expect(tab_stops).to eq(%w[File])

    refresh_this_page

    expect(tab_stops).to eq(%w[File])
    cdp_press("Tab")
    expect(cdp_evaluate("document.activeElement.textContent.trim()")).to eq("File")
  end

  it "still takes Tab after its first menu is replaced" do
    visit_a_menubar

    stream :replace, ApplicationController.render(inline: <<~ERB)
      <%= render(UI::MenubarMenuComponent.new(label: "Files")) { |menu| menu.with_item { "New file" } } %>
    ERB

    expect(page).to have_button("Files")
    expect(tab_stops).to eq(%w[Files])
    cdp_press("Tab")
    expect(focused_text).to eq("Files")
  end

  it "still takes Tab after its first menu is removed" do
    visit_a_menubar

    stream :remove

    expect(page).to have_no_button("File", exact: true)
    expect(tab_stops).to eq(%w[Edit])
    cdp_press("Tab")
    expect(focused_text).to eq("Edit")
  end
end
