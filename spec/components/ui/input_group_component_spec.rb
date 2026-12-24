# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::InputGroupComponent, type: :component do
  def input(**attrs) = vc_test_controller.view_context.render(UI::InputComponent.new(name: "price", **attrs))

  def render_price(**options)
    render_inline(described_class.new(**options)) do |group|
      group.with_leading { "$" }
      group.with_trailing { "USD" }
      input(**group.input_attrs(id: "price"))
    end
  end

  it "reads the added text with the control" do
    render_price

    expect(page).to have_css("input#price[aria-describedby='price-leading price-trailing']")
    expect(page).to have_css("#price-leading", exact_text: "$")
    expect(page).to have_css("#price-trailing", exact_text: "USD")
  end

  it "marks the control invalid or disabled when the group is" do
    render_price(invalid: true)
    expect(page).to have_css("input#price[aria-invalid='true']")

    render_price(disabled: true)
    expect(page).to have_css("input#price[disabled]")
  end

  it "does not read a button as a description of the control" do
    render_inline(described_class.new) do |group|
      group.with_trailing { "<button>Apply</button>".html_safe }
      input(**group.input_attrs(id: "code"))
    end

    expect(page).to have_button("Apply")
    expect(page).to have_css("input#code:not([aria-describedby])")
  end

  it "says where the missing id goes" do
    expect { described_class.new.input_attrs }.to raise_error(ArgumentError, /control's id/)
  end
end
