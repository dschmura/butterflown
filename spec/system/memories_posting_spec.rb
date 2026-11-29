require "rails_helper"

RSpec.describe "Posting a memory", :photos, type: :system, community_members: true do
  def photo_file
    Rails.root.join("tmp", "pier-#{SecureRandom.hex(4)}.jpg").tap { |path| File.binwrite(path, jpeg_with_location) }
  end

  it "shares words and a photo from the feed, with the warning previewed as the feed will show it" do
    community = lakeside
    author = member_in(community, user: create(:user, first_name: "Ana", last_name: "Ruiz"))
    sign_in_via_form(author)
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.prompt.share")
    expect(page).to have_checked_field(I18n.t("workspaces.memories.form.visibility.only_me"))
    expect_aaa_in_both_themes
    fill_in I18n.t("workspaces.memories.form.words_label"), with: "We rowed to the island before breakfast."
    attach_file I18n.t("workspaces.memories.form.add_photo"), photo_file
    fill_in I18n.t("workspaces.memories.form.alt_label"), with: "Two canoes on a pebble beach"
    fill_in I18n.t("workspaces.memories.form.warning_label"), with: "Grief"
    expect(page).to have_text(I18n.t("workspaces.memories.content_warning", label: "Grief"))
    choose I18n.t("workspaces.memories.form.visibility.community")
    click_button I18n.t("workspaces.memories.form.save")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved"))
    expect(page).to have_css("h1", text: I18n.t("workspaces.memories.show.heading", credit: "Ana Ruiz"))
    find("summary", text: I18n.t("workspaces.memories.content_warning_open", label: "Grief")).click
    expect(page).to have_css("img[alt='Two canoes on a pebble beach']")
    expect(page).to have_text("We rowed to the island before breakfast.")
  end

  it "deletes on the author's word, after saying what that means" do
    community = lakeside
    author = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "Soon gone." } ],
      visibility: "community").tap(&:save!)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    click_button I18n.t("workspaces.memories.edit.delete")
    within("dialog[open]") do
      expect(page).to have_text(I18n.t("workspaces.memories.edit.delete_warning"))
      expect_aaa_in_both_themes
      click_button I18n.t("workspaces.memories.edit.delete")
    end

    expect(page).to have_text(I18n.t("workspaces.memories.destroy.deleted"))
    expect(page).to have_no_text("Soon gone.")
  end

  it "keeps the author's drafts on My Butterflown" do
    community = lakeside
    author = member_in(community)
    community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "Not ready yet." } ]).tap(&:save!)
    sign_in_via_form(author)
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.index.mine")

    within("[data-home-section='drafts']") { expect(page).to have_text("Not ready yet.") }
    expect_aaa_in_both_themes
  end
end
