require "rails_helper"

# Files beside a memory's words, on the form that changes it. See /docs/developer/screens.
RSpec.describe "Files on the memory form", :photos, type: :system, community_members: true, taking_part: true, word_files: true do
  it "keeps a memory's files in sight when it has no photos, to take one off" do
    community = lakeside
    ana = member_in(community)
    files = Array.new(2) { |n| file_part(uploaded_into(community, by: ana), caption: "Page #{n + 1}") }
    memory = community.post_memory(author: ana, visibility: "community", resources: [ { kind: "written_reflection", body: "The letters." }, *files ]).tap(&:save!)
    sign_in_via_form(ana)

    visit edit_workspace_memory_path(community, memory)
    expect(page).to have_field(form_text("caption_label"), with: "Page 1")
    expect_aaa_in_both_themes
    within("fieldset", text: "File 1") { check form_text("remove_file") }
    click_button form_text("audience_line.save_changes")

    expect(page).to have_current_path(workspace_memory_path(community, memory))
    expect(page).to have_text("Page 2")
    expect(page).to have_no_text("Page 1")
  end
end
