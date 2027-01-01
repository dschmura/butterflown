require "rails_helper"

RSpec.describe "Adding photos to a memory", :photos, type: :system, community_members: true, taking_part: true do
  def photos_named(*names, bytes: jpeg_with_location)
    folder = Dir.mktmpdir
    names.map { |name| File.join(folder, name).tap { |path| File.binwrite(path, bytes) } }
  end

  def new_photos = all("[data-memory-new-photo]")

  # As if dragged in from a folder on the computer.
  def drop_on(selector, *files)
    page.execute_script(<<~JS, selector, files)
      const dropped = new DataTransfer()
      arguments[1].forEach(([name, type]) => dropped.items.add(new File(["x"], name, { type })))
      const target = document.querySelector(arguments[0])
      window.dropsTaken = ["dragover", "drop"].map((name) =>
        !target.dispatchEvent(new DragEvent(name, { bubbles: true, cancelable: true, dataTransfer: dropped })))
    JS
  end

  it "opens a chooser that takes several, and says so beside the choice" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    page.execute_script(<<~JS)
      document.querySelector("[data-memory-form-target='picker']").addEventListener("click", (event) => {
        event.preventDefault()
        window.chooserTakesSeveral = event.target.multiple
      })
    JS

    click_button form_text("add.button")
    find("[role='menuitem']", text: form_text("add.photos_hint", count: 10)).click

    expect(page.evaluate_script("window.chooserTakesSeveral")).to be(true)
    expect(page).to have_text(form_text("add.drag"))
  end

  it "offers a place under the writing to drop media, which opens the chooser when it is pressed" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    place = find_button(form_text("add.media"))
    page.execute_script(<<~JS)
      document.querySelector("[data-memory-form-target='picker']").addEventListener("click", (event) => {
        event.preventDefault()
        window.chooserOpened = true
      })
    JS

    place.send_keys(:enter)
    expect(page.evaluate_script("window.chooserOpened")).to be(true)
    page.execute_script("document.querySelector('h1').dispatchEvent(Object.assign(new DragEvent('dragover', { bubbles: true, cancelable: true, dataTransfer: (() => { const held = new DataTransfer(); held.items.add(new File(['x'], 'pier.jpg', { type: 'image/jpeg' })); return held })() })))")
    expect(place).to match_css("[data-dragging]")
    expect_aaa_in_both_themes
    drop_on("[data-memory-form-target~='dropPlace']", %w[pier.jpg image/jpeg])

    expect(page).to have_css("[data-memory-new-photo]", count: 1)
    expect(place).to match_css(":not([data-dragging])")
  end

  it "takes several dragged in together, and says which file can't be kept" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))

    drop_on("h1", %w[pier.jpg image/jpeg], %w[notes.txt text/plain], [ "dock.HEIC", "" ])

    expect(page).to have_css("[data-memory-new-photo]", count: 2)
    expect(new_photos.map { |block| block.first("[data-photo-name]", visible: :all).text(:all) }).to eq(%w[pier.jpg dock.HEIC])
    expect(page).to have_text(form_text("photos_picked.added_other", count: 2))
    expect(page).to have_css("[data-editor-messages-target='status']", text: "notes.txt")
  end

  it "sorts photos and other files chosen in one go, as when they are dropped" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)

    pick_photos(*photos_named("pier.jpg"), Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s, *photos_named("dock.jpg"))

    expect(page).to have_css("[data-memory-new-photo]", count: 2)
    expect(page).to have_text(form_text("photos_picked.added_other", count: 2))
    expect(page).to have_css("[data-memory-file]", text: "sample.pdf", count: 1)
    expect(page).to have_text(form_text("photos_picked.files_added_one"), wait: 10)
    expect_aaa_in_both_themes
    from_the_menu_on("sample.pdf", step_text("remove_one"))
    expect(page).to have_no_text(form_text("photos_picked.files_added_one"))
  end

  it "counts the files picked without a photo, those of this pick alone" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pdf = Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s

    pick_photos pdf, pdf
    expect(page).to have_text(form_text("photos_picked.files_added_other", count: 2), wait: 10)
    pick_photos pdf

    expect(page).to have_text(form_text("photos_picked.files_added_one"), wait: 10)
  end

  it "leaves a file's buttons where they are as it is counted, though another was taken off meanwhile" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    page.execute_script(<<~JS)
      const { send } = XMLHttpRequest.prototype
      const sending = (send) => Object.assign(XMLHttpRequest.prototype, { send })
      const held = []
      sending(function (body) { held.push(() => send.call(this, body)) })
      window.letUploadsGo = () => { sending(send); held.forEach((go) => go()) }
    JS
    top = -> { find("[data-memory-file] [aria-haspopup]").evaluate_script("this.getBoundingClientRect().top + window.scrollY") }
    pick_photos(*Array.new(2) { Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s })
    expect(page).to have_css("[data-file-adding]", count: 2)
    first("[data-memory-file] [aria-haspopup]").click
    find("[role='menuitem']", text: step_text("remove_one")).click
    expect(page).to have_css("[data-file-adding]", count: 1)
    adding = top.call

    page.execute_script("window.letUploadsGo()")

    expect(page).to have_text(form_text("photos_picked.files_added_one"), wait: 10)
    expect(top.call).to eq(adding)
  end

  it "offers photos and every other kind the community takes in its chooser" do
    community = lakeside
    community.update!(file_limits: { "pdf" => { "enabled" => false } })
    allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
    sign_in_via_form(member_in(community))

    visit new_workspace_memory_path(community)

    offered = find("[data-memory-form-target='picker']", visible: :all)["accept"].split(",")
    expect(offered).to include("image/jpeg", ".heic", "video/*", "audio/*")
    expect(offered).not_to include("application/pdf")
  end

  it "keeps the page when photos are dropped beside the box, and leaves the writing its own drops" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))

    drop_on("h1", %w[pier.jpg image/jpeg])

    expect(page.evaluate_script("window.dropsTaken")).to eq([ true, true ])
    expect(page).to have_css("[data-memory-new-photo]", count: 1)
    drop_on("lexxy-editor", %w[dock.jpg image/jpeg])
    expect(page).to have_css("[data-memory-new-photo]", count: 1)
  end

  it "takes several at once, shows each one, and saves them undescribed on a memory for its author alone" do
    community = lakeside
    author = member_in(community)
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    expect(page).to have_no_css("[data-memory-new-photo]")

    pick_photos(*photos_named("pier.jpg", "dock.jpg", "lake.jpg"))

    expect(page).to have_css("[role=status]", text: form_text("photos_picked.added_other", count: 3))
    expect(page).to have_css("[data-memory-new-photo]", count: 3)
    expect(new_photos.map { |block| block.first("[data-photo-name]", visible: :all).text(:all) }).to eq(%w[pier.jpg dock.jpg lake.jpg])
    expect(new_photos.map { |block| block.find("img")["naturalWidth"].to_i }).to all(be_positive)
    expect_aaa_in_both_themes
    click_button step_text("describe_photo", number: 2)
    from_the_menu_of(2, "remove_one")
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(all("[data-photo-grid] button img").map { |image| image["alt"] })
      .to eq([ 1, 2 ].map { |number| I18n.t("memories.photo_numbered_undescribed", number: number) })
    expect(Memory.sole.own_parts.map(&:alt_text)).to contain_exactly(be_blank, be_blank)
  end

  it "asks for the missing descriptions before it shares, and keeps the photos meanwhile" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pick_photos(*photos_named("pier.jpg", "dock.jpg"))
    describe_photo(1, "The pier")
    choose_audience "community"

    click_button form_text("audience_line.save_community")

    expect(page).to have_text(form_text("alt_missing"), count: 1)
    expect(page.evaluate_script("document.activeElement === document.querySelectorAll('[data-memory-new-photo] input[type=text][name$=\"[alt_text]\"]')[1]")).to be(true)
    expect(Memory.count).to eq(0)
    expect_aaa_in_both_themes
    fill_in form_text("alt_label"), with: "The dock"
    expect(page).to have_no_text(form_text("alt_missing"))
    click_button step_text("done")
    click_button form_text("audience_line.save_community")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved"))
    expect(Memory.sole.own_parts.map(&:alt_text)).to eq([ "The pier", "The dock" ])
  end

  it "lets a draft go undescribed, whatever audience was picked" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pick_photos(*photos_named("pier.jpg", "dock.jpg"))
    choose_audience "community"

    click_button form_text("save_draft")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
  end

  it "asks for a saved photo's description when its memory is shared later, unless the photo is to go" do
    community = lakeside
    author = member_in(community)
    uploads = photos_named("pier.jpg", "dock.jpg", "lake.jpg").map { |path| { kind: "photo", photo: Rack::Test::UploadedFile.new(path, "image/jpeg") } }
    memory = community.post_memory(author: author, resources: uploads).tap(&:save!)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    choose_audience "community"
    describe_photo(1, "The pier")
    click_button step_text("describe_photo", number: 3)
    from_the_menu_of(3, "remove_one")
    click_button form_text("audience_line.save_community")
    expect(page).to have_text(step_text("position", number: 2, total: 2))
    expect(page).to have_text(form_text("alt_missing"))
    fill_in form_text("alt_label"), with: "The dock"
    click_button undo_removing
    click_button step_text("done")
    describe_photo(3, "The lake")
    click_button form_text("audience_line.save_community")

    expect(page).to have_css("[data-photo-grid] img[alt='The pier']")
    expect(page).to have_css("[data-photo-grid] button", count: 3)
    expect(memory.reload.visibility).to eq("community")
  end

  it "leaves out a photo that is too big and any past the limit, and says which" do
    stub_const("Memory::Composing::PHOTOS_AT_A_TIME", 2)
    stub_const("MemoryResource::Photo::MAX_BYTES", 5.kilobytes)
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    huge = photos_named("huge.jpg", bytes: "x" * 6.kilobytes)

    pick_photos(*huge, *photos_named("pier.jpg", "dock.jpg", "lake.jpg"))

    expect(page).to have_text(form_text("photos_picked.too_big", name: "huge.jpg"))
    expect(page).to have_text(form_text("photos_picked.added_other", count: 2))
    expect(page).to have_text(form_text("photos_picked.left_out_one"))
    expect(page).to have_css("[data-memory-new-photo]", count: 2)
  end

  it "still opens the chooser for other files once there is no room for a photo" do
    stub_const("Memory::Composing::PHOTOS_AT_A_TIME", 1)
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pick_photos(*photos_named("pier.jpg"))
    expect(page).to have_css("[data-memory-new-photo]", count: 1)
    page.execute_script(<<~JS)
      document.querySelector("[data-memory-form-target='picker']").addEventListener("click", (event) => {
        event.preventDefault()
        window.chooserOpened = true
      })
    JS

    click_button form_text("add.button")
    find("[role='menuitem']:not([aria-disabled='true'])", text: form_text("add.photos")).click

    expect(page.evaluate_script("window.chooserOpened")).to be(true)
  end

  it "puts a photo picked again back with its description after a refused save" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pier = photos_named("pier.jpg")
    pick_photos(*pier, *photos_named("huge.png", bytes: png_declaring(10_000, 10_001)))
    describe_photo(1, "The pier")

    click_button form_text("audience_line.save_only_me")
    expect(page).to have_css("[data-slot='error-summary']:focus")
    expect(page).to have_text(form_text("photo_again", name: "pier.jpg"))
    expect_aaa_in_both_themes
    pick_photos(*pier)

    expect(page).to have_css("[data-memory-new-photo]", count: 2)
    expect(new_photos.first).to have_css("[data-photo-name]", text: "pier.jpg")
    expect(new_photos.first).to have_field(form_text("alt_label"), with: "The pier")
    new_photos.last.click_button form_text("remove_new_photo", number: 2)
    pick_photos(*photos_named("dock.jpg"))
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(Memory.sole.own_parts.map(&:alt_text)).to match([ "The pier", be_blank ])
  end
end
