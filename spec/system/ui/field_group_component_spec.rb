# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Field group component", type: :system do
  # Pixels between each child of a group and the next, one list per group on the page.
  def gaps_in_each_group
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("[data-slot='field-group']"), (group) => {
        const boxes = Array.from(group.children, (child) => child.getBoundingClientRect());
        return boxes.slice(1).map((box, index) => Math.round(box.top - boxes[index].bottom));
      })
    JS
  end

  %w[default mixed].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/field_group_component/#{scenario}"

      expect(page).to have_css("[data-slot='field-group']")
      expect_aaa_in_both_themes(include: [ "[data-slot='field-group']" ])
    end
  end

  it "puts the same space between fields, a separator and a fieldset" do
    visit "/rails/view_components/ui/field_group_component/mixed"

    expect(page).to have_css("fieldset [data-slot='field-group']")
    expect(gaps_in_each_group).to eq([ [ 24, 24 ], [ 24 ] ])
  end

  it "puts the same space above a button, which keeps its own width" do
    visit "/rails/view_components/ui/field_group_component/default"

    button = find_button("Reserve a seat").rect
    group = find("[data-slot='field-group']").rect
    expect(gaps_in_each_group).to eq([ [ 24, 24 ] ])
    expect(button["width"]).to be < group["width"]
  end
end
