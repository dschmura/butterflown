# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Sparkline component accessibility", type: :system do
  %w[default beside_text few_values sized_and_colored].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/sparkline_component/#{scenario}"

      expect(page).to have_css("svg polyline")
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end
end
