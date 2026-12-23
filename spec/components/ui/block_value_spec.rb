# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::BlockValue, type: :component do
  def shown_for(value)
    component = Class.new(ApplicationComponent) do
      include UI::BlockValue

      def call = content_tag(:p, content.presence || "nothing")
    end
    stub_const("ExampleFactComponent", component)
    render_inline(component.new) { value }

    page.find("p").text
  end

  { 0 => "0", Date.new(2026, 3, 4) => "2026-03-04", false => "false", :active => "active", "Robin" => "Robin" }.each do |value, text|
    it "shows #{value.inspect} as #{text}" do
      expect(shown_for(value)).to eq(text)
    end
  end

  it "shows nothing for nil, or for the list an empty loop returns" do
    expect(shown_for(nil)).to eq("nothing")
    expect(shown_for([])).to eq("nothing")
  end

  it "escapes a string that isn't marked safe" do
    shown_for("<b>Robin</b>")

    expect(page).to have_no_css("b")
    expect(page).to have_css("p", exact_text: "<b>Robin</b>")
  end
end
