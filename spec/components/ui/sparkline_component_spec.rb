# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::SparklineComponent, type: :component do
  def points = page.find("svg > polyline", visible: :all)[:points]

  it "spreads the values evenly, with the highest at the top" do
    render_inline(described_class.new(values: [ 0, 5, 10 ]))

    expect(points).to eq("2.0,22.0 50.0,12.0 98.0,2.0")
  end

  it "draws equal values as a flat line, and no values as nothing" do
    render_inline(described_class.new(values: [ 7, 7 ]))
    expect(points).to eq("2.0,12.0 98.0,12.0")

    render_inline(described_class.new(values: []))
    expect(page).to have_no_css("svg > *", visible: :all)
  end

  it "is a named image with a label, and hidden from screen readers without one" do
    render_inline(described_class.new(values: [ 1, 2 ], label: "Sign-ups rose this week"))
    expect(page).to have_css("svg[role='img'][aria-label='Sign-ups rose this week']:not([aria-hidden])")

    render_inline(described_class.new(values: [ 1, 2 ]))
    expect(page).to have_css("svg[aria-hidden='true']:not([role])")
  end

  it "refuses values that are not numbers" do
    expect { described_class.new(values: [ 1, nil ]) }.to raise_error(ArgumentError, /values:/)
  end
end
