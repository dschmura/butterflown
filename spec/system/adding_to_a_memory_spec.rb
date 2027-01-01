require "rails_helper"

# One button in the writing's toolbar adds photos, video, sound, a PDF or a link. See /docs/developer/screens.
RSpec.describe "Adding things to a memory", :photos, type: :system, community_members: true, taking_part: true, word_files: true do
  def writing(community = lakeside)
    author = member_in(community)
    sign_in_via_form(author)
    visit new_workspace_memory_path(community)
    expect(page).to have_button(form_text("add.button"))
    author
  end

  def choose_to_add(kind)
    click_button form_text("add.button")
    find("[role='menuitem']", text: form_text("add.#{kind}")).click
  end

  def pick(path) = find("[data-memory-form-target='picker']", visible: :all).set(path)

  def recording(extension, *source)
    require_media_tools("ffmpeg", "ffprobe", "exiftool")
    path = File.join(Dir.mktmpdir, "tape.#{extension}")
    system("ffmpeg", "-v", "error", "-y", *source, path, exception: true)
    path
  end

  def drop_beside_the_writing(name, type)
    page.execute_script(<<~JS, name, type)
      const dropped = new DataTransfer()
      dropped.items.add(new File(["x"], arguments[0], { type: arguments[1] }))
      document.querySelector("h1").dispatchEvent(new DragEvent("drop", { bubbles: true, cancelable: true, dataTransfer: dropped }))
    JS
  end

  it "offers every kind of file in one choice, with their limits, and gives focus back on Escape" do
    require_media_tools("ffmpeg", "ffprobe", "exiftool")
    writing

    click_button form_text("add.button")

    expect(all("[role='menuitem']").map { |item| item.find("[data-add-name]").text })
      .to eq(%w[photos link].map { |kind| form_text("add.#{kind}") })
    expect(page).to have_text("Up to 10 photos together, video up to 10 minutes and 500 MB, sound up to 30 minutes and 100 MB, and PDFs up to 50 MB")
    offer, writing_box = [ first("[role='menuitem']"), find("lexxy-editor") ].map { |part| part.evaluate_script("this.getBoundingClientRect().width") }
    expect(offer).to be < writing_box * 0.7
    expect_aaa_in_both_themes
    find(":focus").send_keys(:escape)
    expect(page).to have_no_css("[role='menuitem']")
    expect(page).to have_button(form_text("add.button"), focused: true)
  end

  it "stands before the link in the toolbar at any width, and says its name to a pointer and to the keyboard" do
    writing
    add = find_button(form_text("add.button"))
    name = ->(opacity) { have_css("span[aria-hidden]", text: form_text("add.button"), style: { "opacity" => opacity }, visible: :all) }

    expect(page).to name.call("0")
    add.hover
    expect(page).to name.call("1")
    find("body").send_keys(:escape)
    expect(page).to name.call("0")
    find("h1").hover
    with_viewport(390, 844) do
      # Both at once, and until they hold: the toolbar is drawn again as the window narrows.
      expect(page).to have_css("lexxy-toolbar button[name='link']") { |button|
        plus, link = button.evaluate_script("[this.closest('lexxy-toolbar').querySelector('[data-memory-add-target=menu] button'), this].map((one) => one.getBoundingClientRect().toJSON())")
        plus.values_at("top", "width", "height") == link.values_at("top", "width", "height") && (link["left"] - plus["right"]).between?(0, 8)
      }
      expect_aaa_in_both_themes
    end
    find("lexxy-editor [contenteditable]").click
    cdp_press("shift+Tab")
    all("lexxy-toolbar button").size.times { cdp_press("ArrowRight") unless add.matches_css?(":focus", wait: 0) }
    expect(page).to have_button(form_text("add.button"), focused: true)
    expect(page).to name.call("1")
    cdp_press("ArrowDown")
    expect(page).to have_css("[role='menuitem']:focus", text: form_text("add.photos"))
    cdp_press("ArrowRight")
    expect(page).to have_css("[role='menuitem']:focus", text: form_text("add.photos"))
  end

  it "leaves the photos out of view until there is one, and the writing's own file buttons out altogether" do
    writing

    expect(page).to have_no_css("#memory-photos-heading")
    expect(page).to have_css("lexxy-toolbar button[name='bold']")
    expect(page).to have_no_css("lexxy-toolbar button[name='image'], lexxy-toolbar button[name='file']")
    pick_photos jpeg_tempfile
    expect(page).to have_css("#memory-photos-heading")
    click_button step_text("describe_photo", number: 1)
    from_the_menu_of(1, "remove_one")
    expect(page).to have_no_css("[data-photo-face]")
    expect(page).to have_text(step_text("removed_one"))
    expect(focused_text).to eq(undo_removing)
  end

  def beside_the_photos(name) = find("[data-memory-file]", text: name, wait: 10)

  it "puts a video beside the photos, though nothing is written, and plays it once it is ready" do
    video = recording("mp4", "-f", "lavfi", "-i", "testsrc=size=320x180:rate=15:duration=2", "-pix_fmt", "yuv420p")
    writing

    pick video
    expect(page).to have_css("h2", text: "Media", exact_text: true)
    beside_the_photos("tape.mp4")
    caption_the_file("tape.mp4", "The last race")
    expect(page).to have_no_text(form_text("file_adding"), wait: 10)
    expect(page).to have_no_css("lexxy-editor .attachment")
    expect_aaa_in_both_themes
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    2.times { perform_enqueued_jobs(only: StoredFile::ProcessJob) }
    page.refresh

    expect(page).to have_css("video[controls][src*='/files/'][poster*='/files/']")
    expect(page).to have_text("The last race")
    expect_aaa_in_both_themes
    visit home_path
    expect(page).to have_css("[data-home-memory]", text: I18n.t("memories.word_files.video", count: 1))
  end

  it "says why a file of a kind it doesn't take was left out" do
    path = File.join(Dir.mktmpdir, "notes.txt").tap { |file| File.write(file, "x") }
    writing

    pick path

    expect(page).to have_css("[data-editor-messages-target='status']", text: "notes.txt")
    expect(page).to have_no_css("[data-memory-file]")
  end

  it "says why a file that couldn't be sent was left out, and takes its place away" do
    writing
    allow(StoredFiles.config).to receive(:workspace_storage).and_return(0)

    drop_beside_the_writing("song.mp3", "audio/mpeg")

    expect(page).to have_css("[data-editor-messages-target='status']", text: "song.mp3", wait: 10)
    expect(page).to have_no_css("[data-memory-file]")
  end

  it "waits for a file still on its way rather than saving without it" do
    writing
    page.execute_script("window.XMLHttpRequest = class extends XMLHttpRequest { send() {} }")
    drop_beside_the_writing("song.mp3", "audio/mpeg")
    beside_the_photos("song.mp3")

    click_button form_text("audience_line.save_only_me")

    expect(focused_text).to include(form_text("file_adding"))
    expect(page).to have_css("[data-memory-file]")
  end

  it "changes the caption of a file the memory already holds" do
    community = lakeside
    author = member_in(community)
    file = file_part(uploaded_into(community, by: author), caption: "The programme")
    memory = community.post_memory(author:, visibility: "only_me", resources: [ file ]).tap(&:save!)
    sign_in_via_form(author)
    visit edit_workspace_memory_path(community, memory)

    caption_the_file(find("[data-memory-file] legend").text, "The 1979 programme")
    click_button form_text("audience_line.save_changes")

    expect(page).to have_text("The 1979 programme")
  end

  it "takes a file off again before it is saved, and gives focus back" do
    writing
    drop_beside_the_writing("song.mp3", "audio/mpeg")
    expect(page).to have_text(form_text("photos_picked.files_added_one"), wait: 10)

    from_the_menu_on("song.mp3", step_text("remove_one"))

    expect(page).to have_no_css("[data-memory-file]")
    expect(focused_text).to eq(undo_removing)
  end

  it "takes a recording let go beside the writing" do
    require_media_tools("ffmpeg", "ffprobe", "exiftool")
    writing

    drop_beside_the_writing("song.mp3", "audio/mpeg")

    expect(beside_the_photos("song.mp3")).to have_css("[data-file-icon='audio']")
    expect(page).to have_no_css("[data-memory-new-photo], lexxy-editor .attachment")
  end

  it "adds a link by its address alone, and asks again for one that isn't an address" do
    writing

    choose_to_add "link"
    expect(page.evaluate_script("document.activeElement.id")).to eq(find_field(form_text("add.link_label"))[:id])
    fill_in form_text("add.link_label"), with: "the club"
    find_field(form_text("add.link_label")).send_keys(:enter)
    expect(page).to have_css("[aria-invalid=true]")
    expect(page).to have_text(form_text("add.link_invalid"))
    expect_aaa_in_both_themes
    fill_in form_text("add.link_label"), with: "club.example/regatta"
    click_button form_text("add.link_add")

    expect(page).to have_no_field(form_text("add.link_label"))
    expect(page).to have_css("lexxy-editor a[href='https://club.example/regatta']")
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_css("[data-memory-words] a[href='https://club.example/regatta']")
  end

  it "closes the link field on Escape and sends nothing" do
    writing
    choose_to_add "link"

    find_field(form_text("add.link_label")).send_keys("club.example", :escape)

    expect(page).to have_no_field(form_text("add.link_label"))
    expect(page).to have_button(form_text("add.button"), focused: true)
    expect(page).to have_no_css("lexxy-editor a")
  end

  it "offers no kind the community has turned off" do
    community = lakeside
    community.update!(file_limits: { "video" => { "enabled" => false }, "pdf" => { "enabled" => false } })
    writing(community)

    click_button form_text("add.button")

    offer = find("[role='menuitem']", text: form_text("add.photos"))
    expect(offer).to have_text("Up to 10 photos together")
    expect(offer).to have_no_text(/video|PDF/)
  end

  it "is on a reflection too" do
    community = lakeside
    memory = community_memory(community, person_in(community, "Ana", "Ruiz"))
    sign_in_via_form(member_in(community))
    visit new_workspace_memory_reflection_path(community, memory)

    choose_to_add "link"
    fill_in form_text("add.link_label"), with: "https://club.example/"
    click_button form_text("add.link_add")

    expect(page).to have_css("lexxy-editor a[href='https://club.example/']")
  end
end
