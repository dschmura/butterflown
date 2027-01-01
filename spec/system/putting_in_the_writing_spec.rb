require "rails_helper"

# A memory's photos and files, placed inside its writing from its form. See /docs/developer/screens.
RSpec.describe "Putting media in a memory's writing", :photos, type: :system, community_members: true, taking_part: true, word_files: true do
  def placing(key) = form_text("placing.#{key}")

  # The name each shows by in the writing.
  def in_the_writing = all("lexxy-editor action-text-attachment").map(&:text)

  def a_pdf = Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s

  def on_a_new_memory
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
  end

  it "puts a file being added in the writing by its caption, and shows it there once saved" do
    on_a_new_memory
    write_words form_text("words_label"), with: "She wrote to us."
    pick_photos a_pdf
    expect(page).to have_css("[data-file-words][value*='sgid']", visible: :all, wait: 10)

    from_the_menu_on("sample.pdf", placing("put"))

    expect(page).to have_css("lexxy-editor action-text-attachment", text: "sample.pdf")
    expect(page).to have_css("[role='status']", text: placing("placed"), visible: :all)
    expect(page).to have_button(step_text("more_file", name: "sample.pdf"), focused: true)
    caption_the_file("sample.pdf", "The letter home.")
    expect(page).to have_css("lexxy-editor action-text-attachment", text: "The letter home.")
    expect_aaa_in_both_themes
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    parts = Memory.sole.resources
    expect(parts.kind_written_reflection.sole.placed_ids).to eq([ parts.kind_file.sole.id ])
  end

  it "takes one out of the writing by its menu, or by taking it off the memory" do
    community = lakeside
    ana = member_in(community)
    files = Array.new(2) { |n| file_part(uploaded_into(community, by: ana), caption: "Page #{n + 1}") }
    memory = community.post_memory(author: ana, visibility: "community", resources: [ { kind: "written_reflection", body: "The letters." }, *files ]).tap(&:save!)
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)

    first, second = all("[data-memory-file] legend", count: 2).map(&:text)
    [ first, second ].each { |file| from_the_menu_on(file, placing("put")) }
    expect(page).to have_css("lexxy-editor action-text-attachment", count: 2)
    from_the_menu_on(first, placing("take"))
    expect(page).to have_css("lexxy-editor action-text-attachment", count: 1, text: "Page 2")
    from_the_menu_on(second, step_text("remove_one"))
    expect(page).to have_no_css("lexxy-editor action-text-attachment")
    from_the_menu_on(first, placing("put"))
    click_button form_text("audience_line.save_changes")

    expect(page).to have_current_path(workspace_memory_path(community, memory))
    expect(memory.resources.kind_written_reflection.sole.placed_ids).to eq([ memory.resources.kind_file.sole.id ])
    expect(memory.resources.kind_file.sole.word_file_descriptions.values.sole[:caption]).to eq("Page 1")
  end

  it "keeps a file's place when the save doesn't go through" do
    on_a_new_memory
    write_words form_text("words_label"), with: "She wrote to us."
    pick_photos a_pdf
    expect(page).to have_css("[data-file-words][value*='sgid']", visible: :all, wait: 10)
    caption_the_file("sample.pdf", "The letter home.")
    from_the_menu_on("sample.pdf", placing("put"))
    page.execute_script("document.querySelector('[name=\"memory[place]\"]').removeAttribute('maxlength')")
    fill_in form_text("where.label"), with: "a" * 300
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_css("[data-slot='error-summary']")
    expect(page).to have_css("lexxy-editor action-text-attachment", text: "The letter home.")
    fill_in form_text("where.label"), with: "Jones Hall"
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(Memory.sole.resources.kind_written_reflection.sole.placed_ids).to eq([ Memory.sole.resources.kind_file.sole.id ])
  end

  def from_menu(number, choice)
    click_button step_text("more", number: number)
    find("[role='menuitem']", text: choice, exact_text: true).click
  end

  it "puts a photo being added in the writing by its picture and description, and shows it there once saved" do
    on_a_new_memory
    write_words form_text("words_label"), with: "Flat calm."
    pick_photos jpeg_tempfile, jpeg_tempfile
    expect(page).to have_css("[data-photo-face]", count: 2)

    from_menu(2, placing("put"))

    expect(page).to have_css("lexxy-editor action-text-attachment img[src^='data:image/jpeg']")
    expect(page).to have_css("[data-photo-placed-mark]", count: 1)
    describe_photo(2, "The dock")
    expect(page).to have_css("lexxy-editor action-text-attachment", text: "The dock")
    expect_aaa_in_both_themes
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    dock = Memory.sole.resources.kind_photo.find { |photo| photo.alt_text == "The dock" }
    expect(Memory.sole.resources.kind_written_reflection.sole.placed_ids).to eq([ dock.id ])
    expect(page).to have_css("[data-memory-words] + div img[alt='The dock']")
    expect_aaa_in_both_themes
  end

  it "keeps the place of a photo in the tab's draft, and no copy of its picture" do
    on_a_new_memory
    write_words form_text("words_label"), with: "The dock at dusk."
    pick_photos jpeg_tempfile, jpeg_tempfile
    from_menu(1, placing("put"))
    expect(page).to have_css("lexxy-editor action-text-attachment img[src^='data:image/']")

    drafted = page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      import("controllers/form_draft_controller").then((m) => done(m.serializeForm(document.getElementById("memory-draft-form"))))
    JS

    words = drafted.fetch("memory[own_resources_attributes][0][words]")
    expect(words).to include("The dock at dusk.", 'sgid="new-')
    expect(drafted.to_s).not_to include("data:image")
  end

  it "puts a photo where the cursor was, and lets Backspace take it out again" do
    on_a_new_memory
    write_words form_text("words_label"), with: "Before."
    find(":focus").send_keys(:enter)
    page.driver.browser.keyboard.type("After.")
    find(":focus").send_keys(:up, :end)
    pick_photos jpeg_tempfile, jpeg_tempfile

    from_menu(1, placing("put"))

    expect(page).to have_css("lexxy-editor p:has(action-text-attachment) + p", text: "After.")
    find("lexxy-editor p", text: "After.").click
    find(":focus").send_keys(:home, :backspace, :backspace, :backspace)
    expect(page).to have_no_css("lexxy-editor action-text-attachment")
    expect(page).to have_no_css("[data-photo-placed-mark]")
    expect(page).to have_css("[data-photo-face]", count: 2)
  end

  it "takes a photo out of the writing when it is removed from the memory" do
    community = lakeside
    ana = member_in(community)
    memory = memory_with("The dock", "The pier", community: community, author: ana)
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)

    from_menu(1, placing("put"))
    expect(page).to have_css("lexxy-editor action-text-attachment", text: "The dock")
    from_menu(1, step_text("remove_one"))

    expect(page).to have_no_css("lexxy-editor action-text-attachment")
  end

  def replace_photo(number)
    from_menu(number, step_text("replace"))
    find("[data-photo-replacement]", visible: :all).set(jpeg_tempfile.to_s)
    expect(page).to have_css("[role=status]", text: step_text("replaced"), visible: :all)
  end

  it "keeps a photo's place in the writing when it is replaced, and when that is undone" do
    community = lakeside
    ana = member_in(community)
    memory = memory_with("The dock", "The pier", community: community, author: ana)
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)
    from_menu(1, placing("put"))
    placed = "lexxy-editor action-text-attachment"
    expect(page).to have_css("#{placed} img:not([src^='data:'])")

    replace_photo(1)
    expect(page).to have_css(placed, count: 1, text: "The dock")
    expect(page).to have_css("#{placed} img[src^='data:image/jpeg']")
    expect(page).to have_css("[data-photo-placed-mark]", count: 1)
    click_button "#{step_text("undo")} #{step_text("undo_replacing")}"
    expect(page).to have_css("#{placed} img:not([src^='data:'])")
    replace_photo(1)
    click_button form_text("audience_line.save_changes")

    expect(page).to have_current_path(workspace_memory_path(community, memory))
    dock = memory.resources.reload.kind_photo.find { |photo| photo.alt_text == "The dock" }
    expect(memory.resources.kind_written_reflection.sole.placed_ids).to eq([ dock.id ])
  end

  it "keeps the place of one still being added, even when the form can take no more" do
    stub_const("Memory::Composing::PHOTOS_AT_A_TIME", 1)
    on_a_new_memory
    write_words form_text("words_label"), with: "Flat calm."
    pick_photos jpeg_tempfile
    describe_photo(1, "The dock")
    from_menu(1, placing("put"))
    expect(page).to have_css("lexxy-editor action-text-attachment", text: "The dock")

    replace_photo(1)
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    parts = Memory.sole.resources
    expect(parts.kind_written_reflection.sole.placed_ids).to eq([ parts.kind_photo.sole.id ])
  end

  it "puts a photo and a file being added in a reflection's writing, and keeps them there when it is changed" do
    community = lakeside
    memory = community_memory(community, member_in(community))
    ben = member_in(community)
    sign_in_via_form(ben)
    visit new_workspace_memory_reflection_path(community, memory)
    write_words I18n.t("workspaces.memories.reflections.form.words_label"), with: "I steered."
    pick_photos jpeg_tempfile, a_pdf
    expect(page).to have_css("[data-file-words][value*='sgid']", visible: :all, wait: 10)

    from_the_menu_on("sample.pdf", placing("put"))
    first("[data-photo-open]").click
    click_button step_text("more", number: 1)
    expect(all("[role='menuitem']", minimum: 1).map(&:text)).to eq([ step_text("remove_one") ])
    page.driver.browser.keyboard.type(:escape)
    fill_in form_text("alt_label"), with: "The dock"
    click_button step_text("done")
    from_menu(1, placing("put"))
    expect(page).to have_css("lexxy-editor action-text-attachment", count: 2)
    expect_aaa_in_both_themes
    click_button I18n.t("workspaces.memories.reflections.form.save")

    expect(page).to have_text(I18n.t("workspaces.memories.reflections.create.saved"))
    theirs = memory.resources.where(contributor: ben)
    expect(theirs.kind_written_reflection.sole.placed_ids).to match_array(theirs.where(kind: %w[photo file]).ids)
    visit edit_workspace_memory_reflection_path(community, memory)
    expect(page).to have_css("lexxy-editor action-text-attachment", count: 2)
    expect(page).to have_css("[data-photo-placed-mark]")
  end

  def press_in_the_writing(name) = find("lexxy-editor action-text-attachment", text: name).click

  it "opens a photo or file larger when it is pressed in the writing" do
    on_a_new_memory
    write_words form_text("words_label"), with: "Flat calm."
    pick_photos jpeg_tempfile, jpeg_tempfile, a_pdf
    expect(page).to have_css("[data-file-words][value*='sgid']", visible: :all, wait: 10)
    describe_photo(2, "The dock")
    from_menu(2, placing("put"))
    from_the_menu_on("sample.pdf", placing("put"))

    press_in_the_writing("The dock")
    expect(find("[data-current]")).to have_field(form_text("alt_label"), with: "The dock", focused: true)
    expect_aaa_in_both_themes
    click_button step_text("done")
    press_in_the_writing("sample.pdf")

    expect(find("[data-current]")).to have_css("[data-file-caption]:focus")
  end

  it "takes a press beside one as the writing's, and stands after it" do
    on_a_new_memory
    write_words form_text("words_label"), with: "Flat calm."
    pick_photos jpeg_tempfile, jpeg_tempfile
    describe_photo(1, "The dock")
    from_menu(1, placing("put"))
    line = find("lexxy-editor action-text-attachment", text: "The dock")

    line.click(x: line.evaluate_script("this.offsetWidth") - 120, y: 20)
    page.driver.browser.keyboard.type("Then rain.")

    expect(page).to have_css("lexxy-editor p", exact_text: "Flat calm.\nThe dock\nThen rain.")
    expect(page).to have_no_css("[data-current]")
  end

  it "shows nothing under one that was pressed but the writing" do
    on_a_new_memory
    write_words form_text("words_label"), with: "Flat calm."
    pick_photos jpeg_tempfile, jpeg_tempfile
    describe_photo(1, "The dock")
    from_menu(1, placing("put"))

    press_in_the_writing("The dock")

    held = find("lexxy-editor action-text-attachment .lexxy-fake-selection", visible: :all)
    expect(held.evaluate_script("this.offsetHeight")).to eq(1)
  end

  it "shows a pencil over one in the writing, as over its thumbnail" do
    on_a_new_memory
    write_words form_text("words_label"), with: "Flat calm."
    pick_photos jpeg_tempfile, a_pdf
    expect(page).to have_css("[data-file-words][value*='sgid']", visible: :all, wait: 10)
    from_menu(1, placing("put"))
    from_the_menu_on("sample.pdf", placing("put"))
    pencil_over = ->(name) do
      have_css("lexxy-editor action-text-attachment > span", text: name) { |media| media.evaluate_script("getComputedStyle(this, '::after').opacity") == "1" }
    end

    [ /dock/, /sample/ ].permutation.each do |one, other|
      find("lexxy-editor action-text-attachment", text: one).hover
      expect(page).to pencil_over.call(one)
      expect(page).not_to pencil_over.call(other)
    end
  end

  it "goes back to the writing when the one opened from there is done" do
    on_a_new_memory
    write_words form_text("words_label"), with: "Flat calm."
    pick_photos jpeg_tempfile, jpeg_tempfile
    from_menu(1, placing("put"))

    press_in_the_writing(/dock/)
    fill_in form_text("alt_label"), with: "The dock"
    click_button step_text("done")
    expect(page).to have_css("lexxy-editor [contenteditable]:focus")
    page.driver.browser.keyboard.type(" Then wind.")

    expect(lines_of_the_writing.join(" ")).to match(/Flat calm\..*The dock.*Then wind\./)
    first("[data-photo-open]").click
    click_button step_text("done")
    expect(page).to have_css("[data-photo-open]:focus")
  end

  it "goes to the thumbnails with All media, though the one open was pressed in the writing" do
    on_a_new_memory
    pick_photos jpeg_tempfile, jpeg_tempfile
    from_menu(2, placing("put"))

    press_in_the_writing(/dock/)
    click_button step_text("all")

    expect(page).to have_css("[data-photo-open]:focus")
  end

  it "goes back to where it stood in the writing when it was replaced meanwhile" do
    with_a_photo_between_two_lines
    press_in_the_writing("The dock")
    replace_photo(1)

    click_button step_text("done")
    expect(page).to have_css("lexxy-editor [contenteditable]:focus")
    page.driver.browser.keyboard.type("Then wind.")

    expect(lines_of_the_writing.join(" ")).to match(/One\. The dock.*Then wind\..*Two\./)
  end

  # Each line of the writing, one placed there by the name it shows.
  def lines_of_the_writing
    page.evaluate_script("[...document.querySelector('lexxy-editor[data-memory-words] [contenteditable]').children].map((line) => line.textContent.trim()).filter(Boolean)")
  end

  def with_a_photo_between_two_lines
    community = lakeside
    ana = member_in(community)
    memory = memory_with("The dock", "The pier", community: community, author: ana)
    placed = ActionController::Base.helpers.content_tag("action-text-attachment", "", sgid: photo_described(memory, "The dock").attachable_sgid, "content-type": WrittenWords::MARKER)
    memory.resources.kind_written_reflection.sole.update!(words: "<p>One.</p>#{placed}<p>Two.</p>")
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)
    expect(page).to have_css("lexxy-editor action-text-attachment", text: "The dock")
    memory
  end

  it "puts a photo back where it stood in the writing when its removal is undone" do
    memory = with_a_photo_between_two_lines

    from_menu(1, step_text("remove_one"))
    expect(page).to have_no_css("lexxy-editor action-text-attachment")
    click_button undo_removing

    expect(page).to have_css("lexxy-editor action-text-attachment", text: "The dock")
    expect(lines_of_the_writing).to eq([ "One.", "The dock", "Two." ])
    click_button form_text("audience_line.save_changes")
    expect(page).to have_css("#memory-heading")
    expect(memory.resources.kind_written_reflection.sole.placed_ids).to eq([ photo_described(memory, "The dock").id ])
  end

  it "puts two photos that stood side by side back in their order" do
    community = lakeside
    ana = member_in(community)
    memory = memory_with("The dock", "The pier", community: community, author: ana)
    placed = [ "The dock", "The pier" ].map do |alt|
      ActionController::Base.helpers.content_tag("action-text-attachment", "", sgid: photo_described(memory, alt).attachable_sgid, "content-type": WrittenWords::MARKER)
    end
    memory.resources.kind_written_reflection.sole.update!(words: "#{placed.join}<p>Two.</p>")
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)
    expect(page).to have_css("lexxy-editor action-text-attachment", count: 2)
    [ 1, 0 ].each do |left|
      from_menu(1, step_text("remove_one"))
      expect(page).to have_css("lexxy-editor action-text-attachment", count: left)
    end

    [ 1, 2 ].each do |back|
      find("[data-photo-steps-target='undo']").click
      expect(page).to have_css("lexxy-editor action-text-attachment", count: back)
    end

    expect(in_the_writing).to eq([ "The dock", "The pier" ])
    expect(lines_of_the_writing.last).to eq("Two.")
  end

  it "undoes what was written before a photo was taken off, without bringing the photo back" do
    on_a_new_memory
    write_words form_text("words_label"), with: "Flat calm."
    pick_photos jpeg_tempfile
    from_menu(1, placing("put"))
    expect(page).to have_css("lexxy-editor action-text-attachment")
    from_menu(1, step_text("remove_one"))
    expect(page).to have_no_css("lexxy-editor action-text-attachment")

    undo = find("lexxy-toolbar button[name='undo']", visible: :all)
    3.times { undo.execute_script("this.click()") unless undo.disabled? || undo["aria-disabled"] == "true" }

    expect(page).to have_no_css("lexxy-editor action-text-attachment")
    expect(lines_of_the_writing).to be_empty
  end
end
