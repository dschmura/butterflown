require "rails_helper"

# One button under the writing adds photos, video, sound, a PDF or a link. See /docs/developer/screens.
RSpec.describe "Adding things to a memory", :photos, type: :system, community_members: true, taking_part: true do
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

  def pick_into_the_words(kind, *paths)
    choose_to_add(kind)
    find("[data-memory-add-target='picker']", visible: :all).set(paths)
  end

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

  it "offers every kind from one button, with its limits, and gives focus back on Escape" do
    require_media_tools("ffmpeg", "ffprobe", "exiftool")
    writing

    click_button form_text("add.button")

    expect(all("[role='menuitem']").map { |item| item.find("[data-add-name]").text })
      .to eq(%w[photos video audio pdf link].map { |kind| form_text("add.#{kind}") })
    expect(page).to have_text(form_text("add.recording_hint", minutes: 10, size: "500 MB"))
    expect_aaa_in_both_themes
    find(":focus").send_keys(:escape)
    expect(page).to have_no_css("[role='menuitem']")
    expect(focused_text).to eq(form_text("add.button"))
  end

  it "leaves the photos out of view until there is one, and the writing's own file buttons out altogether" do
    writing

    expect(page).to have_no_css("#memory-photos-heading")
    expect(page).to have_css("lexxy-toolbar button[name='bold']")
    expect(page).to have_no_css("lexxy-toolbar button[name='image'], lexxy-toolbar button[name='file']")
    pick_photos jpeg_tempfile
    expect(page).to have_css("#memory-photos-heading")
    click_button step_text("describe_one", number: 1)
    click_button step_text("remove_one")
    expect(page).to have_no_css("[data-photo-face]")
    expect(page).to have_text(step_text("removed_one"))
    expect(focused_text).to eq(step_text("undo"))
  end

  it "puts a video in the words, though nothing is written, and plays it once it is ready" do
    video = recording("mp4", "-f", "lavfi", "-i", "testsrc=size=320x180:rate=15:duration=2", "-pix_fmt", "yuv420p")
    writing

    pick_into_the_words "video", video
    expect(page).to have_css("lexxy-editor .attachment:not(:has(progress))", text: "tape.mp4", wait: 10)
    click_button form_text("audience_line.save_only_me")
    expect(page).to have_text(I18n.t("workspaces.memories.create.saved_private"))
    2.times { perform_enqueued_jobs(only: StoredFile::ProcessJob) }
    page.refresh

    expect(page).to have_css("[data-memory-words] video[controls][src*='/files/'][poster*='/files/']")
    expect_aaa_in_both_themes
    visit workspace_path(Workspace.find_by!(name: "Lakeside School"))
    expect(page).to have_css("[data-memory-card]", text: I18n.t("memories.word_files.video", count: 1))
  end

  it "says why a file the words don't take was left out" do
    path = File.join(Dir.mktmpdir, "notes.txt").tap { |file| File.write(file, "x") }
    writing

    pick_into_the_words "pdf", path

    expect(page).to have_css("[data-editor-messages-target='status']", text: "notes.txt")
  end

  it "takes a recording let go beside the writing into the words" do
    require_media_tools("ffmpeg", "ffprobe", "exiftool")
    writing

    drop_beside_the_writing("song.mp3", "audio/mpeg")

    expect(page).to have_css("lexxy-editor .attachment", wait: 10)
    expect(page).to have_no_css("[data-memory-new-photo]")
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
    expect(focused_text).to eq(form_text("add.button"))
    expect(page).to have_no_css("lexxy-editor a")
  end

  it "offers no kind the community has turned off" do
    community = lakeside
    community.update!(file_limits: { "video" => { "enabled" => false }, "pdf" => { "enabled" => false } })
    writing(community)

    click_button form_text("add.button")

    expect(page).to have_css("[role='menuitem']", text: form_text("add.photos"))
    expect(page).to have_no_css("[role='menuitem']", text: form_text("add.video"))
    expect(page).to have_no_css("[role='menuitem']", text: form_text("add.pdf"))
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
