# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Metadata list component", type: :system do
  # Each value's place against its label and against the list, in pixels.
  def value_positions
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("dl > div"), (pair) => {
        const list = pair.parentElement.getBoundingClientRect();
        const [label, value] = Array.from(pair.children, (child) => child.getBoundingClientRect());
        return { left: Math.round(value.left - list.left), below: value.top >= label.bottom };
      })
    JS
  end

  %w[default inline aligned columns].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/metadata_list_component/#{scenario}"

      expect(page).to have_css("dl > div > dt + dd")
      expect_aaa_in_both_themes(include: [ "dl" ])
    end
  end

  it "aligned starts every value at the same place, beside its label" do
    visit "/rails/view_components/ui/metadata_list_component/aligned"

    expect(page).to have_css("dt", count: 3)
    expect(value_positions).to eq([ { "left" => 140, "below" => false } ] * 3)
  end

  it "aligned puts each value under its label in a narrow list, however wide the screen" do
    visit "/rails/view_components/ui/metadata_list_component/aligned"
    expect(page).to have_css("dt", count: 3)

    page.execute_script("document.querySelector('dl').style.width = '18rem'")

    expect(value_positions).to eq([ { "left" => 0, "below" => true } ] * 3)
  end
end
