require "rails_helper"

RSpec.describe "Focus outlines in a list group", type: :system do
  it "shows whole on a linked row, and the group keeps its round corners" do
    visit "/rails/view_components/ui/list_group_component/links"
    tab_until_focused "#lg-scope a"

    expect(outline_is_cut_off?).to be(false)
    corners = cdp_evaluate(<<~JS)
      [...document.querySelectorAll("#lg-scope ul, #lg-scope a")].map((box) => {
        const { borderTopLeftRadius, borderBottomRightRadius } = getComputedStyle(box)
        return [ borderTopLeftRadius, borderBottomRightRadius ].map((radius) => parseFloat(radius) > 0)
      })
    JS
    expect(corners).to eq([ [ true, true ], [ true, false ], [ false, false ], [ false, true ] ])
  end
end
