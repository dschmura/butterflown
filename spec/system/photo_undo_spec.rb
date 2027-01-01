require "rails_helper"

RSpec.describe "Keeping what was chosen for a memory's photos", :photos, type: :system, community_members: true, taking_part: true do
  def files(*names, bytes: jpeg_with_location)
    folder = Dir.mktmpdir
    names.map { |name| File.join(folder, name).tap { |path| File.binwrite(path, bytes) } }
  end

  def editing(*descriptions)
    community = lakeside
    author = member_in(community)
    memory = memory_with(*descriptions, community: community, author: author)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)
    expect(page).to have_css("[data-photo-face]", count: descriptions.size) if descriptions.any?
    memory
  end

  # As when someone joins the community: every open page redraws itself.
  def refresh_itself
    page.execute_script("document.addEventListener('turbo:render', () => { document.body.dataset.refreshed = 'yes' }, { once: true }); Turbo.session.refresh(location.href)")
    expect(page).to have_css("body[data-refreshed='yes']")
  end

  it "stands through a page that refreshes itself: a removed photo stays removed, and the cover chosen" do
    editing("The pier", "The dock", "The lake")
    from_the_menu_of(3, "use_cover")
    from_the_menu_of(2, "remove_one")
    expect(page).to have_text(step_text("removed_one"))

    refresh_itself

    expect(page).to have_text(step_text("removed_one"))
    expect(page).to have_css("[data-photo-face]", count: 2)
    expect(photos_on_the_form.first).to eq("The lake")
  end

  it "never brings back more than the form can take" do
    stub_const("Memory::Composing::PHOTOS_AT_A_TIME", 2)
    editing
    pick_photos(*files("one.jpg", "two.jpg"))
    expect(page).to have_css("[data-photo-face]", count: 2)
    from_the_menu_of(1, "remove_one")
    expect(page).to have_text(step_text("removed_one"))

    pick_photos(*files("three.jpg"))

    expect(page).to have_no_button(undo_removing)
    expect(page).to have_css("[data-photo-face]", count: 2)
  end

  it "says only of photos that they stay in Your photos", :word_files do
    community = lakeside
    author = member_in(community)
    photo = { kind: "photo", photo: Rack::Test::UploadedFile.new(jpeg_tempfile, "image/jpeg"), alt_text: "The pier" }
    file = file_part(uploaded_into(community, by: author), caption: "The programme")
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "Flat calm." }, photo, file ]).tap(&:save!)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    from_the_menu_of(1, "remove_one")
    from_the_menu_on(find("[data-memory-file] legend").text, step_text("remove_one"))

    expect(page).to have_text("2 removed. Any photo you’d saved before stays in Your photos.")
  end

  it "opens the photo put back while another is open, so the keyboard stays in view" do
    editing("The pier", "The dock", "The lake")
    from_the_menu_of(1, "remove_one")
    click_button step_text("change", number: 1, description: "The dock")

    click_button undo_removing

    expect(page).to have_field(form_text("alt_label"), with: "The pier", focused: true)
    expect(page).to have_text(step_text("position", number: 1, total: 3))
    expect_aaa_in_both_themes
  end

  it "puts a photo back where it was after the others have moved, and saves the order shown" do
    memory = editing("The pier", "The dock", "The lake")
    photo_described(memory, "The lake").update!(position: 1)
    photo_described(memory, "The pier").update!(position: 2)
    photo_described(memory, "The dock").update!(position: 3)
    page.refresh
    expect(page).to have_css("[data-photo-face]", count: 3)
    from_the_menu_of(1, "remove_one")
    from_the_menu_of(2, "move_earlier")

    click_button undo_removing
    expect(page).to have_css("[data-photo-face]", count: 3)
    shown = photos_on_the_form
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("#memory-heading")
    expect(shown).to eq([ "The lake", "The dock", "The pier" ])
    expect(all("[data-photo-grid] button img").map { |image| image["alt"] }).to eq(shown)
  end

  it "can still be undone when a refused save shows every photo in full" do
    editing
    pick_photos(*files("pier.jpg"), *files("huge.png", bytes: png_declaring(10_000, 10_001)))
    describe_photo(1, "The pier")
    describe_photo(2, "The dock")
    click_button form_text("audience_line.save_changes")
    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect(page).to have_field(form_text("alt_label"), count: 2)

    from_the_menu_of(1, "remove_one")

    expect(page).to have_field(form_text("alt_label"), count: 1)
    expect(page).to have_button(undo_removing, focused: true)
    click_button undo_removing
    expect(page).to have_field(form_text("alt_label"), count: 2)
    expect(page).to have_field(form_text("alt_label"), focused: true)
  end

  it "keeps the cover and the order through a refused save" do
    editing("The pier", "The dock", "The lake")
    from_the_menu_of(3, "move_earlier")
    from_the_menu_of(3, "use_cover")
    chosen = photos_on_the_form
    pick_photos(*files("huge.png", bytes: png_declaring(10_000, 10_001)))
    describe_photo(4, "Too large")

    click_button form_text("audience_line.save_changes")
    expect(page).to have_css("[data-slot='error-summary']:focus")

    expect(chosen).to eq([ "The dock", "The pier", "The lake" ])
    expect(photos_on_the_form).to eq([ *chosen, "Too large" ])
    expect(page.evaluate_script("document.querySelector('[data-cover] input[name$=\"[alt_text]\"]').value")).to eq("The dock")
  end

  it "removes and undoes on a reflection's form too, whose photos have no cover or order" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_reflection_path(community, memory)
    pick_photos(*files("pier.jpg", "dock.jpg"))
    expect(page).to have_css("[data-photo-face]", count: 2)
    click_button step_text("more", number: 1)
    expect(all("[role='menuitem']").map(&:text)).to eq([ form_text("placing.put"), step_text("remove_one") ])
    expect_aaa_in_both_themes
    find("[role='menuitem']", text: form_text("placing.put")).click
    expect(page).to have_css("lexxy-editor [data-chip-name]")

    click_button step_text("more", number: 1)
    find("[role='menuitem']", text: step_text("remove_one")).click
    expect(page).to have_css("[data-photo-face]", count: 1)
    expect(page).to have_text(step_text("removed_one"))
    expect(page).to have_no_text(step_text("removed_stay"))
    click_button undo_removing

    expect(page).to have_css("[data-photo-face]", count: 2)
  end
end
