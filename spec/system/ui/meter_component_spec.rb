# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Meter component accessibility", type: :system do
  %w[default with_value_text tones].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/meter_component/#{scenario}"

      expect(page).to have_css("[role='meter'][aria-labelledby]")
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end
end
