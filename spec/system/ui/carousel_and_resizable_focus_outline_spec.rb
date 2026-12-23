require "rails_helper"

RSpec.describe "Focus outlines in a carousel and a resizable panel", type: :system do
  it "shows whole on a slide's dot" do
    visit "/rails/view_components/ui/carousel_component/default"
    tab_until_focused "[data-carousel-target=dots] button"

    expect(outline_is_cut_off?).to be(false)
  end

  %w[default vertical].each do |direction|
    it "shows whole on the resize handle (#{direction})" do
      visit "/rails/view_components/ui/resizable_component/#{direction}"
      tab_until_focused "[role=separator]"

      expect(outline_is_cut_off?).to be(false)
    end
  end
end
