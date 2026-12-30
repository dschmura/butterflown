require "rails_helper"

RSpec.describe "The edges of what can be pressed or typed in", type: :system, photos: true, community_members: true, taking_part: true do
  def painted(selector, property) = find(selector, match: :first, visible: :all).style(property)[property]

  it "are stronger on a field than on a button, whose words show where it is, on the same ground, with ticks in the community's colour" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    field = "#memory_title"
    expect(page).to have_css(".btn-secondary")

    expect(painted("#memory-link-address", "border-top-color")).to eq(painted(field, "border-top-color"))
    expect(painted(".btn-secondary", "border-top-color")).not_to eq(painted(field, "border-top-color"))
    expect(painted("#memory-link-address", "background-color")).to eq(painted(".btn-secondary", "background-color"))
    expect(painted("main input[type=checkbox]", "accent-color")).to eq(painted("main .btn-primary", "background-color"))
  end

  it "are as strong on a photo's menu and on a tag that can be taken off as on any button" do
    community = lakeside
    author = member_in(community)
    memory = photo_on(carnival(community, author), by: author, alt_text: "Skaters").memory
    memory.tag_with("Lake", by: author)
    sign_in_via_form(author)

    visit edit_workspace_memory_path(community, memory)
    expect(painted("[data-photo-menu] button", "border-top-color")).to eq(painted(".btn-secondary", "border-top-color"))
    button = painted(".btn-secondary", "border-top-color")

    visit workspace_memory_path(community, memory)
    click_link I18n.t("workspaces.memories.side.change_tags")
    expect(page).to have_css("li[data-tagging]")
    expect(painted("li[data-tagging]", "border-top-color")).to eq(button)
  end

  it "lift the chosen way to date a memory off its row in the dark" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    set_theme(:dark)
    lightness = ->(selector) { painted(selector, "background-color")[/oklch\(([\d.]+)/, 1].to_f }

    expect(lightness.("label:has([name*='precision']:checked)")).to be > lightness.("div:has(> label [name*='precision'])")
  end

  it "show a gallery's chosen filter apart from the way to clear it" do
    community = lakeside
    author = member_in(community)
    photo_on(carnival(community, author), by: author, alt_text: "Skaters")
    sign_in_via_form(author)
    visit workspace_gallery_path(community, from: 1987, to: 1987)

    pill = "[data-gallery-chosen] li:first-child a"
    expect(page).to have_css(pill)
    expect(painted(pill, "border-top-color")).to eq(painted("main .btn-primary, main button[type=submit]", "background-color"))
    expect_aaa_in_both_themes
  end
end
