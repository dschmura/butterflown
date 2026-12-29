# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Form builder", type: :system do
  # A test window is in the background, where `:focus` matches nothing.
  before { cdp_command("Emulation.setFocusEmulationEnabled", enabled: true) }

  %w[default with_errors].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/form_builder_component/#{scenario}"

      expect(page).to have_field("Title")
      expect_aaa_in_both_themes(include: [ "form" ])
    end
  end

  it "takes a keyboard from an error to its field, and says what is wrong there" do
    visit "/rails/view_components/ui/form_builder_component/with_errors"
    expect(page).to have_css("[data-slot='error-summary']:focus")

    cdp_press("Tab")
    cdp_press("Enter")

    expect(page).to have_css("#article_title:focus")
    expect(ax_property("#article_title", "invalid")).to eq("true")
    expect(ax_node_for("#article_title").dig("description", "value")).to start_with("can't be blank")
  end

  it "fills in and checks every kind of field with a keyboard" do
    visit "/rails/view_components/ui/form_builder_component/default"
    find_field("Title").click

    cdp_browser.keyboard.type("Hello")
    cdp_press("Tab")
    cdp_browser.keyboard.type("Some words")
    find_field("I accept the terms").execute_script("this.focus()")
    cdp_press("Space")

    expect(page).to have_field("Title", with: "Hello")
    expect(page).to have_field("Body", with: "Some words")
    expect(page).to have_checked_field("I accept the terms")
  end
end
