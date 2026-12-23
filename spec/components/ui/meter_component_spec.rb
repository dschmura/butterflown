# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::MeterComponent, type: :component do
  it "writes out the amount and its maximum, and names the bar by its visible label" do
    render_inline(described_class.new(label: "Seats used", value: 1200, max: 5000, id: "seats"))

    expect(page).to have_css("#seats-label", exact_text: "Seats used")
    expect(page).to have_css("[role='meter'][aria-labelledby='seats-label'][aria-valuenow='1200'][aria-valuemax='5000']")
    expect(page).to have_css("[data-slot='meter-readout']", exact_text: I18n.t!("modelrails_ui.meter.readout", value: "1,200", max: "5,000"))
  end

  it "shows and announces the caller's own words for the amount" do
    render_inline(described_class.new(label: "Storage used", value: 7.2, max: 10, value_text: "7.2 GB of 10 GB"))

    expect(page).to have_css("[data-slot='meter-readout']", exact_text: "7.2 GB of 10 GB")
    expect(page).to have_css("[role='meter'][aria-valuetext='7.2 GB of 10 GB']")
  end

  it "keeps an amount over the range at the maximum" do
    render_inline(described_class.new(label: "Seats used", value: 150))

    expect(page).to have_css("[role='meter'][aria-valuenow='100'] > [style='width: 100.0%']")
  end

  it "refuses an amount that is not a number" do
    expect { described_class.new(label: "Seats used", value: nil) }.to raise_error(ArgumentError, /value:/)
  end
end
