require "rails_helper"

RSpec.describe "A community's gallery", :photos, type: :system, word_files: true, community_members: true, taking_part: true do
  it "goes from the community's page to its photos, and from a photo to its memory" do
    community = lakeside
    author = person_in(community, "Ana", "Ruiz")
    memory = carnival(community, author)
    photo_on(memory, by: author, alt_text: "Skaters on the pond")
    memory_with(*(1..7).map { "Boat #{it}" }, community: community, author: author)
    sound = create(:stored_file, uploader: author, workspace: community, kind: "audio", details: { "duration" => 65 }, description: "The bus singalong")
    memory_with_words(community, author, words_with(sound))
    sound.reload.update_columns(state: "ready")
    sign_in_via_form(member_in(community))
    visit workspace_path(community)

    click_link I18n.t("workspaces.memories.index.gallery")

    expect(page).to have_css("h1", text: I18n.t("workspaces.galleries.show.heading"))
    expect(page).to have_link("Boat 6")
    expect(page).to have_no_link("Boat 7")
    expect(page).to have_link("Sound, 1:05 The bus singalong")
    expect_aaa_in_both_themes

    find("summary", text: I18n.t("workspaces.galleries.filters.open")).click
    choose "Ana Ruiz", allow_label_click: true
    select "1987", from: I18n.t("workspaces.galleries.filters.from")
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.galleries.filters.submit")

    expect(page).to have_css("[data-gallery-chosen]", text: "Ana Ruiz")
    expect(page).to have_css("[data-gallery-chosen]", text: "from 1987 on")
    expect_aaa_in_both_themes
    click_link "Skaters on the pond"

    expect(page).to have_css("h1", text: "Winter Carnival")
  end
end
