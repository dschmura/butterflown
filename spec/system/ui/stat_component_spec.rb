# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Stat component accessibility", type: :system do
  %w[default with_change rising_costs flat].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/stat_component/#{scenario}"

      expect(page).to have_css("[data-slot='stat-value']")
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end
end
