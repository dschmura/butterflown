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
    expect(page).to have_css("[data-photo-words]", text: "Page 1")
    expect_aaa_in_both_themes
    from_the_menu_on(first("[data-memory-file] legend").text, step_text("remove_one"))
    click_button form_text("audience_line.save_changes")

    expect(page).to have_current_path(workspace_memory_path(community, memory))
    expect(page).to have_text("Page 2")
    expect(page).to have_no_text("Page 1")
  end

  it "has a menu on each file, to put it in the writing or take it off, which Undo brings back" do
    community = lakeside
    ana = member_in(community)
    files = Array.new(2) { |n| file_part(uploaded_into(community, by: ana), caption: "Page #{n + 1}") }
    memory = community.post_memory(author: ana, visibility: "community", resources: [ { kind: "written_reflection", body: "The letters." }, *files ]).tap(&:save!)
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)
    names = all("[data-memory-file] legend").map(&:text)

    from_the_menu_on(names.first, form_text("placing.put"))
    expect(page).to have_css("lexxy-editor action-text-attachment", text: "Page 1")
    names.each { |name| from_the_menu_on(name, step_text("remove_one")) }
    expect(page).to have_text(step_text("removed_other", count: 2))
    expect(page).to have_no_text(step_text("removed_stay"))
    expect(page).to have_no_css("lexxy-editor action-text-attachment")
    expect_aaa_in_both_themes
    click_button undo_removing
    expect(page).to have_button(step_text("open_file", name: "#{names.last}: Page 2"), focused: true)
    click_button form_text("audience_line.save_changes")

    expect(page).to have_current_path(workspace_memory_path(community, memory))
    expect(memory.resources.kind_file.sole.word_file_descriptions.values.sole[:caption]).to eq("Page 2")
  end

  it "opens a file larger to caption it, after the photos, and goes back to them all with Done" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    pick_photos jpeg_tempfile, clip("dock.webm")
    expect(page).to have_text(form_text("photos_picked.files_added_one"), wait: 10)
    expect(page).to have_css("[data-memory-file] [data-photo-words]", text: "dock.webm")
    expect_aaa_in_both_themes

    click_button step_text("describe_photo", number: 1)
    click_button step_text("next")
    expect(page).to have_text(step_text("position", number: 2, total: 2))
    expect(page).to have_field(form_text("caption_label"), focused: true)
    expect(page).to have_css("[data-photo-name]", text: "dock.webm")
    expect(page).to have_no_button(form_text("audience_line.save_only_me"))
    expect_aaa_in_both_themes
    with_viewport(390, 844) do
      click_button step_text("previous")
      click_button step_text("next")
      expect(page).to have_css("[data-photo-name]", text: "dock.webm")
      expect(page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")).to be(true)
    end
    fill_in form_text("caption_label"), with: "The last race"
    expect(page).to have_css("[data-photo-seen-words]", text: "The last race")
    find("[data-file-caption]").send_keys(:enter)

    expect(page).to have_css("[data-memory-file] [data-photo-words]", text: "The last race")
    expect(page).to have_button(step_text("open_file", name: "dock.webm: The last race"), focused: true)
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(Memory.sole.resources.kind_file.sole.word_file_descriptions.values.sole[:caption]).to eq("The last race")
  end

  it "asks when and where of a file, and shows them to others only if its author says so" do
    community = lakeside
    ana = member_in(community)
    memory = community.post_memory(author: ana, visibility: "community", resources: [ file_part(uploaded_into(community, by: ana), caption: "Page 1") ]).tap(&:save!)
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)

    open_the_file(find("[data-memory-file] legend").text)
    file = find("[data-memory-file]")
    file.fill_in form_text("when.year"), with: "1998"
    file.select "May", from: form_text("when.part")
    file.fill_in form_text("place_label"), with: "The pond"
    file.check form_text("share_details_label")
    expect(file).to have_no_text(form_text("own_caption"))
    expect_aaa_in_both_themes
    click_button step_text("done")
    expect(page).to have_css("[data-memory-file] [data-photo-meta]", text: "May 1998 · The pond")
    click_button form_text("audience_line.save_changes")

    expect(page).to have_css("[data-file-when-where]", text: "May 1998 · The pond")
    expect(memory.resources.kind_file.sole).to have_attributes(taken_on: "1998-05", share_details: true)
  end

  it "sends nothing of a file taken off while it is still being added, and doesn't wait for it" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    write_words form_text("words_label"), with: "The letters."
    page.execute_script("Object.assign(XMLHttpRequest.prototype, { send() {} })")
    pick_photos Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s

    from_the_menu_on("sample.pdf", step_text("remove_one"))
    click_button form_text("audience_line.save_only_me")

    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(Memory.sole.resources.map(&:kind)).to eq([ "written_reflection" ])
  end

  it "leaves a file's buttons where they are when it has been added" do
    community = lakeside
    ana = member_in(community)
    memory = community.post_memory(author: ana, resources: [ file_part(uploaded_into(community, by: ana), caption: "Page 1") ]).tap(&:save!)
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)
    top = -> { find("[data-memory-file] [aria-haspopup]").evaluate_script("this.getBoundingClientRect().top") }

    added = top.call
    find("[data-file-adding]", visible: :all).execute_script("this.hidden = false")

    expect(page).to have_text(form_text("file_adding"))
    expect(top.call).to eq(added)
  end

  it "keeps the page as long as it is when a file has been added, among the thumbnails or open" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    page.execute_script("Object.assign(XMLHttpRequest.prototype, { send() {} })")
    pick_photos Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s
    length_as_it_is_added = -> {
      adding = find("[data-file-adding]")
      [ false, true ].map { |gone| adding.evaluate_script("(this.hidden = #{gone}, document.documentElement.scrollHeight)") }.tap { adding.execute_script("this.hidden = false") }
    }

    expect(find("[data-file-adding] [data-adding-words]").text).to eq(form_text("file_adding_short"))
    expect(length_as_it_is_added.call.uniq.size).to eq(1)
    find("[data-memory-file] [data-photo-open]").click
    expect(page).to have_field(form_text("caption_label"))

    expect(length_as_it_is_added.call.uniq.size).to eq(1)
  end

  it "never sends the memory when Enter is pressed in a file's caption, or in a photo's boxes while all are shown" do
    community = lakeside
    ana = member_in(community)
    file = file_part(uploaded_into(community, by: ana), caption: "Page 1")
    memory = community.post_memory(author: ana, visibility: "community", resources: [ { kind: "written_reflection", body: "The letters." }, file ]).tap(&:save!)
    photo_on(memory, by: ana, alt_text: "The pier")
    sign_in_via_form(ana)
    visit edit_workspace_memory_path(community, memory)
    open_the_file(find("[data-memory-file] legend").text)
    fill_in(form_text("caption_label"), with: "Page 1 of 2").send_keys(:enter)
    click_button step_text("change", number: 1, description: "The pier")
    find("[data-current]").fill_in form_text("place_label"), with: "a" * 201
    click_button step_text("done")
    click_button form_text("audience_line.save_changes")
    expect(page).to have_css("[data-photo-refused]")

    within("[data-photo-refused]") { find_field(form_text("place_label")).set("Jones Hall").send_keys(:enter) }

    expect(page).to have_field(form_text("place_label"), with: "Jones Hall", focused: true)
    expect(page).to have_field(id: find("[data-file-caption]")[:id], with: "Page 1 of 2")
    expect(memory.reload.own_resources.find_by(kind: "photo").place).to be_nil
  end

  def drop_onto_the_page(path, type)
    page.execute_script(<<~JS, Base64.strict_encode64(File.binread(path)), File.basename(path), type)
      const bytes = Uint8Array.from(atob(arguments[0]), (letter) => letter.charCodeAt(0))
      const dropped = new DataTransfer()
      dropped.items.add(new File([bytes], arguments[1], { type: arguments[2] }))
      document.querySelector("main").dispatchEvent(new DragEvent("drop", { bubbles: true, cancelable: true, dataTransfer: dropped }))
    JS
  end

  { "photo" => [ "avatar.png", "image/png", "[data-photo-face]" ], "PDF" => [ "stored_files/sample.pdf", "application/pdf", "[data-memory-file]" ] }.each do |kind, (file, type, shown)|
    it "keeps a #{kind} dropped onto the page when the page refreshes itself" do
      community = lakeside
      sign_in_via_form(member_in(community))
      visit new_workspace_memory_path(community)
      expect(page).to have_button(form_text("add.button"))

      drop_onto_the_page(Rails.root.join("spec/fixtures/files", file), type)
      expect(page).to have_css(shown)
      refresh_this_page

      expect(page).to have_css(shown)
    end
  end

  it "says a file wasn't added when its upload was left behind, and lets the memory be saved" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    page.execute_script("Object.assign(XMLHttpRequest.prototype, { send() {} })")
    pick_photos Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s
    expect(page).to have_text(form_text("file_adding"))
    from_the_menu_on("sample.pdf", form_text("placing.put"))
    click_link "Timeline", match: :first
    expect(page).to have_css("h1", text: "Timeline")

    page.execute_script("history.back()")

    expect(page).to have_text("sample.pdf couldn't be added.")
    expect(page).to have_no_css("[data-memory-file]")
    write_words form_text("words_label"), with: "The letters."
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(Memory.sole.resources.sole.words.body.to_html).to eq("<p>The letters.</p>")
  end

  def status = "[data-memory-files-target='status']"

  it "says each file by name as it is being added and once it is, and offers Undo for one taken off" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    page.execute_script(<<~JS, status)
      window.said = []
      const status = document.querySelector(arguments[0])
      new MutationObserver(() => window.said.push(status.textContent)).observe(status, { childList: true })
    JS
    folder = Dir.mktmpdir
    letters = %w[one.pdf two.pdf].map { |name| File.join(folder, name).tap { |path| FileUtils.cp(Rails.root.join("spec/fixtures/files/stored_files/sample.pdf"), path) } }

    pick_photos(*letters)
    expect(page).to have_css("[data-file-words][value*='sgid']", visible: :all, count: 2, wait: 10)

    page.document.synchronize { page.evaluate_script("['one.pdf added.', 'two.pdf added.'].every((line) => window.said.join(' ').includes(line))") or raise Capybara::ElementNotFound }
    expect(page.evaluate_script("window.said").first).to include("one.pdf: ", "two.pdf: ")
    from_the_menu_on("one.pdf", step_text("remove_one"))
    expect(page).to have_css("[role='status']", text: step_text("removed_one"), visible: :all)
    expect(page).to have_button(undo_removing, focused: true)
    expect(page).to have_css("[data-memory-file]", count: 1, text: "two.pdf")
  end

  it "goes back to the save button once the file it waited for is there" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    page.execute_script(<<~JS)
      const { send } = XMLHttpRequest.prototype
      const sending = (send) => Object.assign(XMLHttpRequest.prototype, { send })
      sending(function (body) { window.letGo = () => { sending(send); send.call(this, body) } })
    JS
    pick_photos Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s
    expect(page).to have_text(form_text("file_adding"))

    click_button form_text("audience_line.save_only_me")
    expect(page).to have_css("[data-file-adding]:focus")
    page.document.synchronize { page.evaluate_script("window.letGo ? (window.letGo(), true) : false") or raise Capybara::ElementNotFound }

    expect(page).to have_button(form_text("audience_line.save_only_me"), focused: true, wait: 10)
  end

  it "shows a video while its length is read, holds the save until it is in, and lets it be taken off" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    page.execute_script("Object.defineProperty(HTMLMediaElement.prototype, 'src', { set() {}, configurable: true })")

    pick_photos clip("dock.webm"), clip("pier.webm")

    expect(page).to have_css("[data-file-adding]", count: 2, wait: 3)
    from_the_menu_on("pier.webm", step_text("remove_one"))
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_css("[data-file-adding]:focus", wait: 3)
    expect(page).to have_button(form_text("audience_line.save_only_me"), focused: true, wait: 15)
    expect(page).to have_css("[data-memory-file]", count: 1, text: "dock.webm")
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    expect(Memory.sole.resources.sole).to be_kind_file
  end

  it "gives no place to a video already known to be too big" do
    community = lakeside
    community.update!(file_limits: { "video" => { "size" => 1 } })
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    page.execute_script(<<~JS, "[data-memory-files-target='status']")
      const status = document.querySelector(arguments[0])
      window.said = []
      new MutationObserver(() => window.said.push(status.textContent)).observe(status, { childList: true })
    JS

    pick_photos clip("dock.webm")

    expect(page).to have_css("[data-editor-messages-target='status']", text: "Videos can be up to")
    expect(page).to have_no_css("[data-memory-file]")
    expect(page.evaluate_script("window.said")).to be_empty
  end

  it "keeps saying why one file was refused once the video picked with it is in" do
    community = lakeside
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    notes = File.join(Dir.mktmpdir, "notes.txt").tap { |path| File.write(path, "Notes.") }

    pick_photos notes, clip("dock.webm")

    expect(page).to have_css("[data-file-words][value*='sgid']", visible: :all, wait: 10)
    expect(page).to have_css("[data-editor-messages-target='status']", text: "notes.txt can't be added.")
  end

  it "keeps saying why a video was refused when a file picked after it goes in" do
    community = lakeside
    community.update!(file_limits: { "video" => { "seconds" => 1 } })
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    page.execute_script(<<~JS)
      const src = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, "src")
      const reading = []
      Object.defineProperty(HTMLMediaElement.prototype, "src", { ...src, set(value) { reading.push(() => src.set.call(this, value)) } })
      window.readVideos = () => reading.splice(0).forEach((read) => read())
      const { send } = XMLHttpRequest.prototype
      const sending = (send) => Object.assign(XMLHttpRequest.prototype, { send })
      const held = []
      sending(function (body) { held.push(() => send.call(this, body)) })
      window.letUploadsGo = () => { sending(send); held.forEach((go) => go()) }
    JS
    pick_photos clip("concert.webm")
    expect(page).to have_css("[data-memory-file]", text: "concert.webm")
    pick_photos Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s
    expect(page).to have_css("[data-memory-file]", text: "sample.pdf")
    page.execute_script("window.readVideos()")
    expect(page).to have_css("[data-editor-messages-target='status']", text: "concert.webm is 1 minute long")

    page.execute_script("window.letUploadsGo()")

    expect(page).to have_css("[data-file-words][value*='sgid']", visible: :all, wait: 10)
    expect(page).to have_text(form_text("photos_picked.files_added_one"))
    expect(page).to have_css("[data-editor-messages-target='status']", text: "concert.webm is 1 minute long")
  end

  it "moves on to the next file when one is refused while its caption is written" do
    community = lakeside
    allow_any_instance_of(Workspaces::WordUploadsController).to receive(:create) { |uploads| uploads.head(:too_many_requests) }
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    page.execute_script(<<~JS)
      const { send } = XMLHttpRequest.prototype
      const held = []
      Object.assign(XMLHttpRequest.prototype, { send(body) { held.push(() => send.call(this, body)) } })
      window.letAnUploadGo = () => held.shift()()
    JS
    pick_photos(*Array.new(2) { Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s })
    first("[data-memory-file] [data-photo-open]").click
    first("[data-file-caption]").send_keys("The letter")

    page.execute_script("window.letAnUploadGo()")
    expect(page).to have_css("[data-memory-file]", count: 1)
    expect(page).to have_css("[data-memory-file] [aria-haspopup]:focus")
    page.execute_script("window.letAnUploadGo()")

    expect(page).to have_no_css("[data-memory-file]")
    expect(page).to have_button(form_text("add.button"), focused: true)
  end

  it "passes over one taken off when the one being captioned is refused" do
    community = lakeside
    allow_any_instance_of(Workspaces::WordUploadsController).to receive(:create) { |uploads| uploads.head(:too_many_requests) }
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    page.execute_script(<<~JS)
      const { send } = XMLHttpRequest.prototype
      const held = []
      Object.assign(XMLHttpRequest.prototype, { send(body) { held.push(() => send.call(this, body)) } })
      window.letAnUploadGo = () => held.shift()()
    JS
    pick_photos(*Array.new(3) { Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s })
    expect(page).to have_css("[data-memory-file]", count: 3)
    within(all("[data-memory-file]")[1]) { find("[aria-haspopup]").click }
    find("[role='menuitem']", text: step_text("remove_one"), exact_text: true).click
    first("[data-memory-file] [data-photo-open]").click
    first("[data-file-caption]").send_keys("The letter")

    page.execute_script("window.letAnUploadGo()")

    expect(page).to have_css("[data-memory-file]", count: 1)
    expect(page).to have_css("[data-memory-file] [aria-haspopup]:focus")
  end

  it "says when someone has as many videos waiting as one person can, and adds the rest" do
    community = lakeside
    ana = member_in(community)
    (StoredFile::VIDEOS_WAITING_LIMIT - 1).times { create(:stored_file, kind: "video", state: "waiting", uploader: ana) }
    sign_in_via_form(ana)
    visit new_workspace_memory_path(community)

    pick_photos clip("dock.webm"), clip("pier.webm")

    expect(page).to have_css("[data-editor-messages-target='status']", text: "couldn't be added. You already have as many videos waiting as one person can.", wait: 10)
    expect(page).to have_css("[data-memory-file]", count: 1)
    expect_aaa_in_both_themes
  end

  it "says when someone has added too many files in a few minutes" do
    community = lakeside
    ana = member_in(community)
    allow_any_instance_of(Workspaces::WordUploadsController).to receive(:create) { |uploads| uploads.head(:too_many_requests) }
    sign_in_via_form(ana)
    visit new_workspace_memory_path(community)

    pick_photos Rails.root.join("spec/fixtures/files/stored_files/sample.pdf").to_s

    expect(page).to have_css("[data-editor-messages-target='status']", text: "That's a lot of files in a few minutes.")
  end
end
