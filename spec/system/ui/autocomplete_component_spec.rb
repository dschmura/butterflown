# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Autocomplete component", type: :system do
  def field = find_field("City")
  def suggested = page.all("[role='option']", minimum: 0).map(&:text)

  def active
    cdp_evaluate(<<~JS)
      document.getElementById(document.querySelector("[role=combobox]").getAttribute("aria-activedescendant"))?.textContent ?? null
    JS
  end

  def type(text)
    field.click
    cdp_browser.keyboard.type(text)
  end

  def expect_open_list(count)
    expect(page).to have_css("[role='combobox'][aria-expanded='true']")
    expect(page).to have_css("[role='option']", count: count)
    expect(page).to have_css("[role='status']", exact_text: I18n.t!("modelrails_ui.autocomplete.results_other", count: count))
  end

  def expect_closed_list
    expect(page).to have_css("[role='combobox'][aria-expanded='false']")
    expect(page).to have_no_css("[role='listbox']")
    expect(active).to be_nil
  end

  it "passes AAA in both themes, closed and open" do
    visit "/rails/view_components/ui/autocomplete_component/default"
    expect(page).to have_field("City")
    expect_aaa_in_both_themes(include: [ "body" ])

    type("a")
    cdp_press("ArrowDown")

    expect(active).to eq("Amsterdam")
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  it "passes AAA in a form field, and is described by its hint" do
    visit "/rails/view_components/ui/autocomplete_component/in_a_form_field"

    expect(page).to have_field("Job title")
    expect(ax_node_for("[role=combobox]").dig("description", "value")).to eq("Pick one or write your own.")
    expect_aaa_in_both_themes(include: [ "body" ])
  end

  it "suggests what contains the text, says how many there are, and highlights none" do
    visit "/rails/view_components/ui/autocomplete_component/default"
    field.click
    expect_closed_list

    cdp_browser.keyboard.type("A")

    expect_open_list(3)
    expect(suggested).to eq(%w[Amsterdam Athens Prague])
    expect(active).to be_nil
    expect(on_top?("[role=listbox]")).to be(true)
  end

  it "says so, and closes the list, when nothing fits" do
    visit "/rails/view_components/ui/autocomplete_component/default"

    type("Bergen")

    expect(page).to have_css("[role='status']", exact_text: I18n.t!("modelrails_ui.autocomplete.empty"))
    expect_closed_list
    expect(field.value).to eq("Bergen")
  end

  it "picks the highlighted suggestion with Enter, and focus stays in the field" do
    visit "/rails/view_components/ui/autocomplete_component/default"
    type("s")
    expect_open_list(4)

    2.times { cdp_press("ArrowDown") }
    expect(active).to eq("Athens")
    expect(field.value).to eq("s")
    cdp_press("Enter")

    expect_closed_list
    expect(page).to have_field("City", with: "Athens", focused: true)
  end

  it "opens the whole list with Down, or with Up at its end" do
    visit "/rails/view_components/ui/autocomplete_component/default"
    field.click

    cdp_press("ArrowDown")
    expect_open_list(5)
    expect(active).to eq("Amsterdam")

    cdp_press("Escape")
    expect_closed_list
    cdp_press("ArrowUp")
    expect(active).to eq("Prague")
  end

  it "keeps your own text when you leave with Escape or Tab" do
    visit "/rails/view_components/ui/autocomplete_component/default"
    type("Os")
    expect(page).to have_css("[role='status']", exact_text: I18n.t!("modelrails_ui.autocomplete.results_one"))
    cdp_press("ArrowDown")

    cdp_press("Escape")

    expect_closed_list
    expect(page).to have_field("City", with: "Os", focused: true)

    cdp_press("ArrowDown")
    expect(active).to eq("Oslo")
    cdp_press("Tab")

    expect_closed_list
    expect(field.value).to eq("Os")
  end

  it "picks a suggestion with the mouse and leaves focus in the field" do
    visit "/rails/view_components/ui/autocomplete_component/default"
    type("o")

    find("[role='option']", text: "Oslo").click

    expect_closed_list
    expect(page).to have_field("City", with: "Oslo", focused: true)
  end

  it "keeps the list open with its text and highlight when the page refreshes itself" do
    visit "/rails/view_components/ui/autocomplete_component/default"
    type("A")
    2.times { cdp_press("ArrowDown") }
    expect(active).to eq("Athens")

    refresh_this_page

    expect_open_list(3)
    expect(field.value).to eq("A")
    expect(active).to eq("Athens")
    expect(on_top?("[role=listbox]")).to be(true)
  end
end
