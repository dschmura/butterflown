# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Error summary component", type: :system do
  # A test window is in the background, where `:focus` matches nothing.
  before { cdp_command("Emulation.setFocusEmulationEnabled", enabled: true) }

  %w[default with_unlinked_item].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/error_summary_component/#{scenario}"

      expect(page).to have_css("[data-slot='error-summary']:focus")
      expect_aaa_in_both_themes(include: [ "[data-slot='error-summary']" ])
    end
  end

  it "has the focus when the page opens, and Tab goes to its first error" do
    visit "/rails/view_components/ui/error_summary_component/default"
    expect(page).to have_css("[data-slot='error-summary']:focus")

    cdp_press("Tab")

    expect(page).to have_css("a:focus", exact_text: "Title can't be blank")
  end
end
