require "rails_helper"

RSpec.describe "Linking memories", type: :system, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:upstream_author) { member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz")) }
  let(:upstream) { community_memory(community, upstream_author, body: "The spring regatta, in the rain.") }

  it "writes a memory that follows from another, finds each from the other, and lets the upstream author take the link off" do
    writer = member_in(community, user: create(:user, first_name: "Ben", last_name: "Okafor"))
    sign_in_via_form(writer)
    visit workspace_memory_path(community, upstream)

    click_link I18n.t("workspaces.memories.actions.follow")
    expect(find_field(I18n.t("workspaces.memories.form.follows.label")).value).to eq(upstream.id.to_s)
    fill_in I18n.t("workspaces.memories.form.words_label"), with: "The dinner after, when we finally dried off."
    choose I18n.t("workspaces.memories.form.visibility.community")
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.form.save")

    within("[data-follows-from]") { find("a", text: "Ana Ruiz").click }
    within("[data-related-memories]") { expect(page).to have_text("The dinner after") }
    expect_aaa_in_both_themes

    sign_in_via_form(upstream_author)
    visit workspace_memory_path(community, upstream)
    within("[data-related-memories]") { click_button I18n.t("workspaces.memories.show.remove_link") }

    expect(page).to have_text(I18n.t("workspaces.memories.links.destroy.removed"))
    expect(page).to have_no_css("[data-related-memories]")
  end
end
