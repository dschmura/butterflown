# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Link component accessibility", type: :system do
  %w[default external current standalone].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/link_component/#{scenario}"

      expect(page).to have_link(count: 1)
      expect_aaa_in_both_themes(include: [ "a" ])
    end
  end
end
