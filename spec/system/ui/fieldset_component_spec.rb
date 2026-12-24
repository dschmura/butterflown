# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Fieldset component accessibility", type: :system do
  %w[default with_error disabled label_size].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/fieldset_component/#{scenario}"

      expect(page).to have_css("fieldset > legend:first-child")
      expect_aaa_in_both_themes(include: [ "[data-slot='fieldset']" ])
    end
  end

  it "links its hint and error to the group" do
    visit "/rails/view_components/ui/fieldset_component/with_error"

    ids = find("fieldset")["aria-describedby"].split
    expect(ids).not_to be_empty
    expect(ids).to all(satisfy { |id| page.has_css?("fieldset ##{id}") })
  end
end
