# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::ChipGroupComponent, type: :component do
  def render_days(*items)
    render_inline(described_class.new(name: "prefs[days]", label: "Active days", items: items))
  end

  it "names the checkbox with the full word and shows the short one" do
    render_days({ value: "mon", label: "Mon", aria_label: "Monday" })

    expect(page).to have_css("input[type='checkbox'][aria-label='Monday']")
    expect(page).to have_css("label", exact_text: "Mon")
    expect(page).to have_no_css("span[aria-label]")
  end

  it "names the checkbox with its text when there is no full word" do
    render_days({ value: "weekend", label: "Weekend" })

    expect(page).to have_unchecked_field("Weekend")
    expect(page).to have_no_css("input[aria-label]")
  end
end
