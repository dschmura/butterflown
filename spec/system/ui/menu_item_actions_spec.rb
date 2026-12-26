require "rails_helper"

RSpec.describe "A menu item with an action of the app's own", type: :system do
  def show(template)
    visit "/rails/view_components/ui/kbd_component/default"
    page.evaluate_async_script(<<~JS, ApplicationController.render(inline: template))
      const [ html, done ] = arguments
      window.printed = []
      import("@hotwired/stimulus").then(({ Controller }) => {
        Stimulus.register("report", class extends Controller {
          print({ currentTarget }) { window.printed.push(currentTarget.textContent.trim()) }
        })
        document.body.innerHTML = `<main data-controller="report">${html}</main>`
        requestAnimationFrame(() => requestAnimationFrame(done))
      })
    JS
  end

  def expect_it_printed_and_closed(item, opener:)
    expect(page).to have_no_css("[role=menu]")
    expect(page.evaluate_script("window.printed")).to eq([ item ])
    expect(focused_text).to eq(opener)
  end

  def expect_it_ran_once_and_a_click_outside_closes_the_menu
    expect(page).to have_css("[role=menu]")
    expect(page.evaluate_script("window.printed.length")).to eq(1)

    cdp_click_at(1300, 1300)

    expect(page).to have_no_css("[role=menu]")
  end

  it "runs the action and closes a dropdown menu" do
    show <<~ERB
      <%= render(UI::DropdownMenuComponent.new) do |menu| %>
        <% menu.with_trigger { "Actions" } %>
        <% menu.with_item(data: { action: "click->report#print" }) { "Print" } %>
      <% end %>
    ERB
    click_button "Actions"

    click_button "Print"

    expect_it_printed_and_closed "Print", opener: "Actions"
  end

  {
    "data: { }" => %(data: { controller: "report", action: "click->report#print" }),
    "data- names" => %("data-controller": "report", "data-action": "click->report#print")
  }.each do |spelling, data|
    it "runs an action given to the whole dropdown menu as #{spelling}, and a click outside still closes it" do
      show <<~ERB
        <%= render(UI::DropdownMenuComponent.new(#{data})) do |menu| %>
          <% menu.with_trigger { "Actions" } %>
          <% menu.with_item { "Print" } %>
        <% end %>
      ERB

      click_button "Actions"

      expect_it_ran_once_and_a_click_outside_closes_the_menu
    end
  end

  it "runs the action of an item in a submenu" do
    show <<~ERB
      <%= render(UI::DropdownMenuComponent.new) do |menu| %>
        <% menu.with_trigger { "Actions" } %>
        <% menu.with_item(submenu: "Export") do |sub| %>
          <% sub.with_item(data: { action: "click->report#print" }) { "Paper" } %>
        <% end %>
      <% end %>
    ERB
    click_button "Actions"
    cdp_press("ArrowRight")
    expect(focused_text).to eq("Paper")

    cdp_press("Enter")

    expect(page).to have_no_button("Paper")
    expect(page.evaluate_script("window.printed")).to eq(%w[Paper])
  end

  it "runs the action and closes a context menu" do
    show <<~ERB
      <%= render(UI::ContextMenuComponent.new) do |menu| %>
        <% menu.with_trigger { "Report" } %>
        <% menu.with_item(data: { action: "click->report#print" }) { "Print" } %>
      <% end %>
    ERB
    find("[role=button]", text: "Report").right_click

    click_button "Print"

    expect_it_printed_and_closed "Print", opener: "Report"
  end

  {
    "data: { }" => %(data: { controller: "report", action: "contextmenu->report#print" }),
    "data- names" => %("data-controller": "report", "data-action": "contextmenu->report#print")
  }.each do |spelling, data|
    it "runs an action given to the whole context menu as #{spelling}, and a click outside still closes it" do
      show <<~ERB
        <%= render(UI::ContextMenuComponent.new(#{data})) do |menu| %>
          <% menu.with_trigger { "Report" } %>
          <% menu.with_item { "Print" } %>
        <% end %>
      ERB

      find("[role=button]", text: "Report").right_click

      expect_it_ran_once_and_a_click_outside_closes_the_menu
    end
  end

  it "runs the action and closes a menubar's menu" do
    show <<~ERB
      <%= render(UI::MenubarComponent.new(label: "Main")) do |bar| %>
        <% bar.with_menu(label: "File") do |menu| %>
          <% menu.with_item(data: { action: "click->report#print" }) { "Print" } %>
        <% end %>
      <% end %>
    ERB
    find("[role=menuitem]", text: "File").click

    find("[role=menuitem]", text: "Print").click

    expect_it_printed_and_closed "Print", opener: "File"
  end

  it "runs an action given to a whole menubar, and the arrow keys still move along it" do
    show <<~ERB
      <%= render(UI::MenubarComponent.new(label: "Main", data: { controller: "report", action: "keydown->report#print" })) do |bar| %>
        <% bar.with_menu(label: "File") { |menu| menu.with_item { "New" } } %>
        <% bar.with_menu(label: "Edit") { |menu| menu.with_item { "Undo" } } %>
      <% end %>
    ERB
    find("[role=menuitem]", text: "File").execute_script("this.focus()")

    cdp_press("ArrowRight")

    expect(focused_text).to eq("Edit")
    expect(page.evaluate_script("window.printed.length")).to eq(1)
  end

  it "runs an action given to one menu of a menubar, and a click outside still closes it" do
    show <<~ERB
      <%= render(UI::MenubarComponent.new(label: "Main")) do |bar| %>
        <% bar.with_menu(label: "File", data: { controller: "report", action: "click->report#print" }) do |menu| %>
          <% menu.with_item { "New" } %>
        <% end %>
      <% end %>
    ERB

    find("[role=menuitem]", text: "File").click

    expect(page).to have_css("[role=menu]")
    expect(page.evaluate_script("window.printed.length")).to eq(1)
    cdp_click_at(1300, 1300)
    expect(page).to have_no_css("[role=menu]")
  end
end
