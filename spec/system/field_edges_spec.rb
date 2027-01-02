require "rails_helper"

# An empty field is only its edge, so that edge meets 3:1 (WCAG 1.4.11). axe measures text alone. A slider has none.
RSpec.describe "The edges of empty fields", :photos, type: :system, community_members: true do
  include ContrastMath

  def rgb(color) = oklch_to_rgb(*color.match(/oklch\(([\d.]+) ([\d.]+) ([\d.]+)/).captures.map(&:to_f).then { |l, c, h| [ l * 100, c, h ] })

  # Each edge against the ground it stands on, by the field it belongs to.
  def edges
    page.evaluate_script(<<~JS).transform_values { |edge, ground| contrast_ratio(rgb(edge), rgb(ground)) }
      Object.fromEntries(Array.from(document.querySelectorAll("#memory-draft-form :is(input:not([type=hidden], [type=file], [type=range]), select, textarea, lexxy-editor)"), (field) => {
        let ground = field.parentElement
        while (getComputedStyle(ground).backgroundColor === "rgba(0, 0, 0, 0)") ground = ground.parentElement
        return [field.id, [getComputedStyle(field).borderBottomColor, getComputedStyle(ground).backgroundColor]]
      }).filter(([id]) => id))
    JS
  end

  it "stand out from the page in both themes" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_css("lexxy-editor [contenteditable]")

    ensure_light_mode
    light = edges
    ensure_dark_mode
    dark = edges

    expect(light.size).to be > 5
    expect(light.merge(dark) { |_, a, b| [ a, b ].min }.select { |_, ratio| ratio < ContrastMath::NON_TEXT_FLOOR }).to eq({})
  end
end
