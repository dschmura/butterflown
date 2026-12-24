# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Input group component", type: :system do
  def group
    find("[data-slot='control']:has(> [data-slot='input-group-control'])")
  end

  def border_widths(element)
    element.style("border-top-width", "border-right-width", "border-bottom-width", "border-left-width").values
  end

  def outline(element)
    element.style("outline-style", "outline-width", "outline-offset").values
  end

  %w[default with_icon with_button with_error disabled].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/input_group_component/#{scenario}"

      expect(group).to be_visible
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end

  { "default" => "Price", "with_icon" => "Country", "with_button" => "Discount code" }.each do |scenario, label|
    it "#{scenario} draws one border, around the whole group" do
      visit "/rails/view_components/ui/input_group_component/#{scenario}"

      expect(border_widths(group)).to eq([ "1px" ] * 4)
      expect(border_widths(find_field(label))).to eq([ "0px" ] * 4)
    end
  end

  it "keeps one border, thicker, around a field with an error" do
    visit "/rails/view_components/ui/input_group_component/with_error"

    expect(border_widths(group)).to eq([ "2px" ] * 4)
    expect(border_widths(find_field("Price"))).to eq([ "0px" ] * 4)
  end

  it "outlines the group, not the control, when the control has focus" do
    visit "/rails/view_components/ui/input_group_component/default"
    expect(outline(group).first).to eq("none")

    cdp_press("Tab")

    expect(page).to have_field("Price", focused: true)
    expect(outline(group)).to eq([ "solid", "2px", "2px" ])
    expect(outline(find_field("Price")).first).to eq("none")
  end

  it "outlines only the button when the button has focus" do
    visit "/rails/view_components/ui/input_group_component/with_button"

    2.times { cdp_press("Tab") }

    expect(page).to have_button("Apply", focused: true)
    expect(outline(find_button("Apply")).first).to eq("solid")
    expect(outline(group).first).to eq("none")
  end
end
