# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::StatComponent, type: :component do
  def delta_text = page.find("[data-slot='stat-delta']").native.text

  it "shows a number with its label, zero included" do
    render_inline(described_class.new(label: "Open tickets")) { 0 }

    expect(page).to have_css("[data-slot='stat-label']", exact_text: "Open tickets")
    expect(page).to have_css("[data-slot='stat-value']", exact_text: "0")
    expect(page).to have_no_css("[data-slot='stat-delta']")
  end

  { up: "stat.up", down: "stat.down", flat: "stat.flat" }.each do |direction, key|
    it "says #{direction} in words, not only with an arrow" do
      render_inline(described_class.new(label: "Sign-ups", delta: "12%", direction: direction)) { 1204 }

      expect(delta_text).to eq(I18n.t!("modelrails_ui.#{key}", delta: "12%"))
      expect(page).to have_css("[data-slot='stat-delta'] svg[aria-hidden='true']")
    end
  end

  { positive: "stat.good", negative: "stat.bad" }.each do |sentiment, key|
    it "reads out a #{sentiment} change as well as coloring it" do
      render_inline(described_class.new(label: "Running costs", delta: "12%", sentiment: sentiment)) { 4310 }

      expect(delta_text).to eq("12% #{I18n.t!("modelrails_ui.#{key}")}")
    end
  end

  it "refuses a stat with no number, or a direction with no change" do
    expect { render_inline(described_class.new(label: "Sign-ups")) }.to raise_error(ArgumentError, /value/)
    expect { described_class.new(label: "Sign-ups", direction: :up) }.to raise_error(ArgumentError, /delta:/)
  end
end
