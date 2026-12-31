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

  it "leaves a file's buttons where they are when it has been added" do
    community = lakeside
    ana = member_in(community)
    memory = community.post_memory(author: ana, resources: [ file_part(uploaded_into(community, by: ana), caption: "Page 1") ]).tap(&:save!)
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)
    top = -> { find("label", text: form_text("remove_file")).evaluate_script("this.getBoundingClientRect().top") }

    added = top.call
    find("[data-file-adding]", visible: :all).execute_script("this.hidden = false")

    expect(page).to have_text(form_text("file_adding"))
    expect(top.call).to eq(added)
  end

  it "never sends the memory when Enter is pressed in a file's caption, or in a photo's boxes while all are shown" do
    community = lakeside
    ana = member_in(community)
    file = file_part(uploaded_into(community, by: ana), caption: "Page 1")
    memory = community.post_memory(author: ana, visibility: "community", resources: [ { kind: "written_reflection", body: "The letters." }, file ]).tap(&:save!)
    photo_on(memory, by: ana, alt_text: "The pier")
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)
    find("[data-file-caption]").send_keys(" of 2", :enter)
    click_button step_text("change", number: 1, description: "The pier")
    fill_in form_text("taken_on_label"), with: "a" * 200
    click_button step_text("done")
    click_button form_text("audience_line.save_changes")
    expect(page).to have_css("[data-photo-refused]")

    within("[data-photo-refused]") { find_field(form_text("place_label")).send_keys("Jones Hall", :enter) }

    expect(page).to have_field(form_text("place_label"), with: "Jones Hall", focused: true)
    expect(page).to have_field(id: find("[data-file-caption]")[:id], with: "Page 1 of 2")
    expect(memory.reload.own_resources.find_by(kind: "photo").place).to be_nil
  end
end
