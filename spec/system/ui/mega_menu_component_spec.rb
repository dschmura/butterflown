# frozen_string_literal: true

require "rails_helper"

# WCAG 2.2 AAA proof for the mega_menu preview: a disclosure button that reveals a
# named <nav> of link columns.
RSpec.describe "Mega menu component accessibility", type: :system do
  %w[default].each do |scenario|
    it "#{scenario} renders a disclosure trigger and passes AAA in both themes" do
      visit "/rails/view_components/ui/mega_menu_component/#{scenario}"

      expect(page).to have_css("[data-controller='mega-menu'] button[aria-expanded]")

      scope = [ "[data-controller='mega-menu']" ]
      expect_aaa_in_both_themes(include: scope)
    end
  end

  it "doesn't announce its button as a menu's, because the panel is a list of links" do
    visit "/rails/view_components/ui/mega_menu_component/default"

    expect(find_button("Products")["aria-haspopup"]).to be_nil
  end
end
