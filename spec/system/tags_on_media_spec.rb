require "rails_helper"

# The tags of a photo or a file, in the box its larger view has on a memory's form. /docs/developer/tags
RSpec.describe "Tags on a photo or file on the memory form", :photos, :word_files, :js, type: :system, community_members: true, taking_part: true do
  def tags_box = find("[data-current]").find_field(form_text("tags.heading"))

  it "tags each once it is open, and keeps them when the memory is saved" do
    community = lakeside
    author = member_in(community)
    file = file_part(uploaded_into(community, by: author), caption: "The letter")
    memory = community.post_memory(author: author, visibility: "community", resources: [ file ]).tap(&:save!)
    photo = photo_on(memory, by: author, alt_text: "The pier")
    photo.tag_with("summer", by: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    click_button step_text("change", number: 1, description: "The pier")
    expect(tags_box.value).to eq("summer")
    expect_aaa_in_both_themes
    tags_box.fill_in with: "pier, regatta"
    tags_box.send_keys(:enter)
    expect(page).to have_css("[data-current]")
    click_button step_text("next")
    tags_box.fill_in with: "Letters"
    expect_aaa_in_both_themes
    click_button step_text("done")
    click_button form_text("audience_line.save_changes")

    expect(page).to have_current_path(workspace_memory_path(community, memory))
    expect(photo.reload.tags.map(&:name)).to contain_exactly("pier", "regatta")
    expect(memory.resources.kind_file.sole.tags.map(&:name)).to eq([ "Letters" ])
  end

  it "offers the community's words to press into the line, and out of it again" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The pier", community: community, author: author)
    %w[Summer regatta].each { |name| memory.tag_with(name, by: author) }
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    click_button step_text("change", number: 1, description: "The pier")

    tags_box.fill_in with: "pier, summer"
    expect(page).to have_css("[data-current] button[aria-pressed=true]", text: "Summer")
    click_button "regatta"
    expect(tags_box.value).to eq("pier, summer, regatta")
    expect_aaa_in_both_themes
    click_button "Summer"
    expect(tags_box.value).to eq("pier, regatta")
    click_button step_text("done")
    click_button form_text("audience_line.save_changes")

    expect(page).to have_current_path(workspace_memory_path(community, memory))
    expect(photo_described(memory, "The pier").tags.map(&:name)).to contain_exactly("pier", "regatta")
  end

  it "tags a photo just chosen, and brings back what was typed when a tag is refused" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pick_photos jpeg_tempfile

    click_button step_text("describe_photo", number: 1)
    tags_box.fill_in with: "a" * 61
    click_button step_text("done")
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_field(form_text("tags.heading"), with: "a" * 61)
    fill_in form_text("tags.heading"), with: "regatta"
    find("input[type=file][name$='[photo]']").set(jpeg_tempfile)
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(Memory.sole.resources.kind_photo.sole.tags.map(&:name)).to eq([ "regatta" ])
  end
end
