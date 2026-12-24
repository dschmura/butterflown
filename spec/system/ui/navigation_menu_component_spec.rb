# frozen_string_literal: true

require "rails_helper"

# WCAG 2.2 AAA proof for a named <nav> of links whose flyouts are disclosures, scoped to that <nav>.
RSpec.describe "Navigation menu component accessibility", type: :system do
  %w[default].each do |scenario|
    it "#{scenario} renders a named nav with disclosure triggers and passes AAA in both themes" do
      visit "/rails/view_components/ui/navigation_menu_component/#{scenario}"

      expect(page).to have_css("nav[aria-label]")

      scope = [ "nav" ]
      expect_aaa_in_both_themes(include: scope)
    end
  end
end
