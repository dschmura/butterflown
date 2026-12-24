# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::FieldsetComponent, type: :component do
  it "names its fields with a visible legend" do
    render_inline(described_class.new(legend: "Delivery address")) { "Fields" }

    expect(page).to have_css("fieldset > legend:first-child", exact_text: "Delivery address")
    expect(page).to have_css("fieldset > [data-slot='control']", text: "Fields")
  end

  it "links its hint and error to the group, error first" do
    render_inline(described_class.new(legend: "Address", id: "address", hint: "Where we send it.", error: "Add a street"))

    expect(page).to have_css("fieldset#address[aria-describedby='address-error address-hint']")
    expect(page).to have_css("p#address-hint", exact_text: "Where we send it.")
    expect(page).to have_css("p#address-error", exact_text: "Add a street")
  end

  it "points at nothing without a hint or an error" do
    render_inline(described_class.new(legend: "Address"))

    expect(page).to have_no_css("[aria-describedby]")
  end

  it "disables every control inside with the browser's own attribute" do
    render_inline(described_class.new(legend: "Address", disabled: true))

    expect(page).to have_css("fieldset[disabled]")
  end

  it "refuses a blank legend, which would leave the group without a name" do
    expect { described_class.new(legend: " ") }.to raise_error(ArgumentError, /legend/)
  end
end
