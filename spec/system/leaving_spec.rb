require "rails_helper"

# Leaving a community and finding your memories on your own page; deleting an account, and being asked on signing
# in whether to cancel. /docs/developer/leaving
RSpec.describe "Leaving and deleting an account", type: :system, community_members: true, taking_part: true do
  it "leaves from the communities list, then finds their memories waiting on their own page" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    community_memory(community, ana, body: "The boathouse at dawn.")
    sign_in_via_form(ana)
    visit workspaces_path

    find(:link, href: new_workspace_leaving_path(community)).click
    expect(page).to have_css("h1", text: I18n.t("workspaces.leavings.new.heading", community: "Lakeside School"))
    expect_aaa_in_both_themes
    check I18n.t("workspaces.leavings.new.remove_name")
    expect(page).to have_checked_field(I18n.t("workspaces.leavings.new.remove_name"))
    click_button I18n.t("workspaces.leavings.new.submit", community: "Lakeside School")

    expect(page).to have_css("h1", text: I18n.t("exits.show.heading", community: "Lakeside School"))
    expect(page).to have_text("The boathouse at dawn.")
    expect_aaa_in_both_themes
    expect(membership_of(ana, community)).to have_attributes(departure: "left", name_removed: true)
  end

  it "deletes a memory from their own page, after a dialog that names it" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    community_memory(community, ana, body: "The boathouse at dawn.")
    membership_of(ana, community).leave!
    sign_in_via_form(ana)
    visit exit_path(community)

    expect(page).to have_css("h1", text: I18n.t("exits.show.heading", community: "Lakeside School"))
    find("[data-exit-delete] button", text: I18n.t("exits.show.delete")).click
    dialog = find("dialog[open]")
    expect(dialog["role"]).to eq("alertdialog")
    expect(dialog).to have_text(I18n.t("exits.show.delete_question", item: "“The boathouse at dawn.”"))
    expect_aaa_in_both_themes
    within(dialog) { click_button I18n.t("exits.show.delete_confirm") }

    expect(page).to have_text(I18n.t("exits.memories.destroy.deleted"))
    expect(page).to have_text(I18n.t("exits.show.empty"))
    expect(Memory.kept.where(author: ana)).to be_empty
  end

  it "shows a community's only owner why they can't leave yet" do
    community = lakeside
    pat = owner_in(community)

    sign_in_via_form(pat)
    visit new_workspace_leaving_path(community)

    expect(page).to have_css("[data-only-owner] h2", text: I18n.t("workspaces.leavings.new.only_owner_heading"))
    expect_aaa_in_both_themes
  end

  it "shows someone removed for cause their memories to download, with nothing to delete" do
    community = lakeside
    pat = owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    community_memory(community, ana, body: "The boathouse at dawn.")
    membership_of(ana, community).remove_for_cause!(by: pat, reason: "Harassment.")
    sign_in_via_form(ana)
    visit exit_path(community)

    expect(page).to have_css("h1", text: I18n.t("exits.show.heading", community: "Lakeside School"))
    expect(page).to have_text("The boathouse at dawn.")
    expect(page).to have_no_css("[data-exit-delete]")
    expect_aaa_in_both_themes
  end

  it "asks to delete the account, then on signing in again asks whether to cancel, and cancels" do
    community = lakeside
    owner_in(community)
    ana = person_in(community, "Ana", "Ruiz")

    sign_in_via_form(ana)
    visit new_settings_account_deletion_path

    expect(page).to have_css("h1", text: I18n.t("settings.account_deletions.new.heading"))
    expect_aaa_in_both_themes
    click_button I18n.t("settings.account_deletions.new.submit")
    expect(page).to have_css("#account_deletion_understood:invalid")
    expect(page).to have_css("h1", text: I18n.t("settings.account_deletions.new.heading"))
    check I18n.t("settings.account_deletions.new.understood", days: 30)
    expect(page).to have_checked_field(I18n.t("settings.account_deletions.new.understood", days: 30))
    click_button I18n.t("settings.account_deletions.new.submit")

    expect(page).to have_css("h1", text: I18n.t("farewells.show.heading"))
    expect_aaa_in_both_themes
    expect(ana.reload.deletion_pending?).to be(true)

    sign_in_via_form(ana)
    visit home_path
    expect(page).to have_css("h1", text: I18n.t("deletion_questions.show.heading"))
    expect_aaa_in_both_themes
    click_button I18n.t("deletion_questions.show.cancel")

    expect(page).to have_text(I18n.t("deletion_questions.create.cancelled"))
    expect(ana.reload.deletion_pending?).to be(false)
    expect(membership_of(ana, community).kept?).to be(true)
  end
end
