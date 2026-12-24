# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::FieldGroupComponent, type: :component do
  it "wraps its fields in a plain div, with no role or name to read out" do
    render_inline(described_class.new) { "Fields" }

    group = page.find("div[data-slot='field-group']", text: "Fields")
    expect(group.native.attributes.keys).to contain_exactly("class", "data-slot")
  end

  it "keeps the caller's classes and attributes" do
    render_inline(described_class.new(class: "max-w-md", id: "address")) { "Fields" }

    expect(page).to have_css("div#address.max-w-md[data-slot='field-group']")
  end
end
