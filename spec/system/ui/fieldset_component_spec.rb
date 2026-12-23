# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Fieldset component accessibility", type: :system do
  %w[default].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/fieldset_component/#{scenario}"

      expect(page).to have_css("fieldset > legend:first-child")
      expect_aaa_in_both_themes(include: [ "[data-slot='fieldset']" ])
    end
  end
end
