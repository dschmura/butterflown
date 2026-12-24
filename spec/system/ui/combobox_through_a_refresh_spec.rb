require "rails_helper"

RSpec.describe "A combobox while the page refreshes itself", type: :system do
  def input = find("[data-combobox-target=input]")
  def submitted = find("input[name=country]", visible: :all).value
  def marked = page.all("[role=option][aria-selected=true]", visible: :all).map { |option| option["data-combobox-value"] }
  def active_option = cdp_evaluate("document.getElementById(document.querySelector('[role=combobox]').getAttribute('aria-activedescendant')).textContent.trim()")
  def visible_options = page.all("[role=option]").map(&:text)

  it "keeps an open list open and on top, with the typed text and the active option" do
    visit "/rails/view_components/ui/combobox_component/default"
    input.click
    cdp_browser.keyboard.type("ca")
    options = visible_options
    expect(active_option).to eq("Canada")

    refresh_this_page

    expect(input.value).to eq("ca")
    expect(visible_options).to eq(options)
    expect(active_option).to eq("Canada")
    expect(page).to have_css("[data-combobox-target=panel]:popover-open")
    cdp_press("Enter")
    expect([ input.value, submitted, marked ]).to eq([ "Canada", "ca", %w[ca] ])
  end

  it "keeps the text, the marked option and the submitted value in agreement" do
    visit "/rails/view_components/ui/combobox_component/default"
    input.click
    cdp_browser.keyboard.type("mex")
    cdp_press("Enter")
    chosen = [ "Mexico", "mx", %w[mx] ]
    expect([ input.value, submitted, marked ]).to eq(chosen)

    refresh_this_page

    expect([ input.value, submitted, marked ]).to eq(chosen)
  end
end
