# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Table component", type: :system do
  %w[default with_toolbar_and_footer scrolling dont_nameless].each do |scenario|
    it "#{scenario} has a name and passes AAA in both themes" do
      visit "/rails/view_components/ui/table_component/#{scenario}"

      expect(page).to have_css("table caption", text: /widget/i, visible: :all)
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end
end
