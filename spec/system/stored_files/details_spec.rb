require "rails_helper"

RSpec.describe "A stored file's details page", type: :system do
  include StoredFileFixtures

  def owner_on_the_details_page(details: { "taken_at" => "2026-05-04T10:20:30+02:00", "gps_latitude" => 51.5, "keywords" => %w[shore dusk] })
    stored_file = ready_stored_file
    stored_file.update!(details:)
    sign_in_via_cookie(stored_file.uploader)
    visit stored_file_details_path(stored_file.signed_id(purpose: :stored_file))
    stored_file
  end

  def field_name(field) = I18n.t("stored_files.details.fields.#{field}")

  def detail_row(field) = find("tr", text: field_name(field))

  def change_button(action, field) = "#{I18n.t("stored_files.details.show.#{action}")} #{field_name(field)}"

  def focused_control = page.evaluate_script("document.activeElement.textContent || document.activeElement.value").squish

  def scrolled_to = page.evaluate_script("window.scrollY")

  it "shows the owner every detail the file records, each hidden, and shows and hides the date taken in place, keeping the owner's place, passing AAA in both themes" do
    with_viewport(1024, 480) do
      stored_file = owner_on_the_details_page

      hidden = I18n.t("stored_files.details.show.hidden")
      expect(detail_row("taken_at")).to have_text(hidden).and have_text(I18n.l(Date.new(2026, 5, 4), format: :long))
      expect(detail_row("gps_latitude")).to have_text(hidden).and have_text("51.5")
      expect(detail_row("keywords")).to have_text(hidden).and have_text("shore, dusk")
      expect_aaa_in_both_themes
      find_button(change_button(:show, "taken_at")).execute_script("this.scrollIntoView({ block: 'center' })")
      before = scrolled_to
      expect(before).to be > 0

      click_button change_button(:show, "taken_at")

      expect(page).to have_no_button(change_button(:show, "taken_at"))
      expect(page).to have_text(I18n.t("stored_files.details.update.shown"))
      expect(detail_row("taken_at")).to have_text(I18n.t("stored_files.details.show.shown"))
      expect(detail_row("gps_latitude")).to have_text(hidden)
      expect(focused_control).to eq(change_button(:hide, "taken_at"))
      expect(scrolled_to).to be_within(2).of(before)
      expect(stored_file.reload.shown_details).to eq([ "taken_at" ])
      expect_aaa_in_both_themes

      click_button change_button(:hide, "taken_at")

      expect(page).to have_no_button(change_button(:hide, "taken_at"))
      expect(page).to have_text(I18n.t("stored_files.details.update.hidden"))
      expect(detail_row("taken_at")).to have_text(hidden)
      expect(focused_control).to eq(change_button(:show, "taken_at"))
      expect(stored_file.reload.shown_details).to be_empty
    end
  end

  it "says the file records no details when it has none" do
    owner_on_the_details_page(details: {})

    expect(page).to have_text(I18n.t("stored_files.details.show.none"))
    expect(page).to have_no_table
    expect(page).to have_no_button(I18n.t("stored_files.details.show.description.use"))
  end

  it "puts the file's own suggestion in the field without a reload, announces it, keeps the owner's words a step of undo away, and saves it only when asked, passing AAA in both themes" do
    stored_file = owner_on_the_details_page(details: { "alt" => "A lighthouse at dusk" })
    description = I18n.t("stored_files.details.show.description.label")
    not_saved = I18n.t("stored_files.details.show.description.not_saved")
    expect(page).to have_text(I18n.t("stored_files.details.show.description.suggestion"))
    expect(page).to have_no_text(not_saved)
    served = page.evaluate_async_script("fetch(location.href).then((answer) => answer.text()).then(arguments[0])")
    expect(Nokogiri::HTML(served).at_xpath("//button[normalize-space()='#{I18n.t("stored_files.details.show.description.use")}']")["hidden"]).not_to be_nil
    hint = find("p", text: I18n.t("stored_files.details.show.description.hint"))
    expect(find_field(description)[:"aria-describedby"].to_s.split).to eq([ hint[:id] ])
    fill_in description, with: "My own words"
    page.execute_script("window.stillTheSamePage = true")

    click_button I18n.t("stored_files.details.show.description.use")

    field = find_field(description, with: "A lighthouse at dusk")
    expect(page.evaluate_script("window.stillTheSamePage")).to be(true)
    expect(page.evaluate_script("document.activeElement.id")).to eq(field[:id])
    expect(page).to have_css("[role=status]", text: I18n.t("stored_files.details.show.description.announced"), visible: :all)
    note = find("p", text: not_saved)
    expect(field[:"aria-describedby"].split).to eq([ hint[:id], note[:id] ])
    expect(stored_file.reload.description).to be_nil
    expect_aaa_in_both_themes

    page.execute_script("document.execCommand('undo')")

    expect(page).to have_field(description, with: "My own words")

    click_button I18n.t("stored_files.details.show.description.use")
    click_button I18n.t("stored_files.details.show.description.save")

    expect(page).to have_no_text(not_saved)
    expect(page).to have_text(I18n.t("stored_files.details.update.described"))
    expect(page).to have_field(description, with: "A lighthouse at dusk")
    expect(page).to have_button(I18n.t("stored_files.details.show.description.use"))
    expect(stored_file.reload.description).to eq("A lighthouse at dusk")
  end

  it "saves a description the owner writes, keeping focus on the save button" do
    stored_file = owner_on_the_details_page
    description = I18n.t("stored_files.details.show.description.label")
    save = I18n.t("stored_files.details.show.description.save")

    fill_in description, with: "A red lighthouse on a grey shore"
    click_button save

    expect(page).to have_text(I18n.t("stored_files.details.update.described"))
    expect(page).to have_field(description, with: "A red lighthouse on a grey shore")
    expect(focused_control).to eq(save)
    expect(stored_file.reload.description).to eq("A red lighthouse on a grey shore")
  end

  it "keeps the suggestion button after the owner saves their own description, and it still fills the field" do
    owner_on_the_details_page(details: { "alt" => "A lighthouse at dusk" })
    description = I18n.t("stored_files.details.show.description.label")

    fill_in description, with: "My own words"
    page.execute_script("document.querySelector('[data-controller=suggestion]').keptByMorph = true")
    click_button I18n.t("stored_files.details.show.description.save")

    expect(page).to have_text(I18n.t("stored_files.details.update.described"))
    expect(page.evaluate_script("document.querySelector('[data-controller=suggestion]').keptByMorph")).to be(true)
    click_button I18n.t("stored_files.details.show.description.use")
    expect(page).to have_field(description, with: "A lighthouse at dusk")
  end

  it "lets the details table scroll sideways on a 320 pixel screen, so no button is cut off, passing AAA in both themes" do
    with_viewport(320) do
      owner_on_the_details_page(details: { "taken_at" => "2026-05-04T10:20:30+02:00", "filename" => "a-very-long-file-name-without-any-breaks-at-all.jpg" })

      expect(page.evaluate_script("document.documentElement.scrollWidth")).to be <= 320
      button = find_button(change_button(:show, "filename"))
      button.execute_script("this.scrollIntoView({ inline: 'end', block: 'center' })")
      visible = button.evaluate_script(<<~JS)
        (() => {
          const own = this.getBoundingClientRect()
          const region = this.closest("table").parentElement.getBoundingClientRect()
          return own.left >= region.left - 1 && own.right <= region.right + 1 && own.right <= window.innerWidth
        })()
      JS
      expect(visible).to be(true)
      expect_aaa_in_both_themes
    end
  end

  it "draws a PDF's, a recording's and a video's page with the right preview, each passing AAA in both themes" do
    owner = create(:user)
    pdf = create(:stored_file, uploader: owner, kind: "pdf", state: "ready", details: { "title" => "Field notes" })
    recording = create(:stored_file, uploader: owner, kind: "audio", state: "ready", details: { "duration" => 3 })
    video = create(:stored_file, uploader: owner, kind: "video", state: "ready", details: { "duration" => 3 }, width: 64, height: 36)
    ready_stored_file(parent: video, workspace: video.workspace, uploader: owner, slot: "poster")
    sign_in_via_form(owner)

    visit stored_file_details_path(pdf.signed_id(purpose: :stored_file))

    expect(page).to have_css("h1", text: I18n.t("stored_files.details.show.title_pdf"))
    expect(page).to have_no_css("main img, main audio, main video")
    expect_aaa_in_both_themes

    visit stored_file_details_path(recording.signed_id(purpose: :stored_file))

    expect(page).to have_css("h1", text: I18n.t("stored_files.details.show.title_audio"))
    expect(page).to have_css("main audio[controls][aria-label='#{I18n.t('stored_files.details.show.preview_audio')}']")
    expect_aaa_in_both_themes

    visit stored_file_details_path(video.signed_id(purpose: :stored_file))

    expect(page).to have_css("h1", text: I18n.t("stored_files.details.show.title_video"))
    expect(page).to have_css("main video[controls][playsinline][poster][aria-label='#{I18n.t('stored_files.details.show.preview_video')}']")
    expect(page.evaluate_script("document.querySelector('main video').paused")).to be(true)
    expect_aaa_in_both_themes
  end

  def video_with_chapters(shown_details: [])
    video = create(:stored_file, kind: "video", state: "ready", width: 64, height: 36, shown_details:,
                                 details: { "duration" => 120, "chapters" => [ { "start" => 0.0, "title" => "Opening" }, { "start" => 75.5, "title" => "Site tour" } ] })
    sign_in_via_form(video.uploader)
    visit stored_file_details_path(video.signed_id(purpose: :stored_file))
    video
  end

  def seek_button(name) = I18n.t("stored_files.details.show.chapters.seek", name:)

  it "moves the page's player to a chapter's start when the owner picks it, and passes AAA in both themes" do
    video_with_chapters
    page.execute_script("HTMLMediaElement.prototype.play = function () { window.playCalled = true; return Promise.resolve() }")

    click_button seek_button("1:15")

    expect(page.evaluate_script("document.querySelector('main video').currentTime")).to eq(75.5)
    expect(page.evaluate_script("window.playCalled === true")).to be(false)
    expect(find("[role='status'][aria-live='polite']", visible: :all, text: I18n.t("stored_files.details.show.chapters.moved", name: "1:15"))).to be_present
    expect(page).to have_css("h2", text: I18n.t("stored_files.details.show.chapters.heading"))
    expect_aaa_in_both_themes
  end

  it "names each chapter by its start alone until the owner shows the chapters, then by its title too" do
    video_with_chapters

    expect(page).to have_button(seek_button("0:00"), exact: true).and have_button(seek_button("1:15"), exact: true)
    expect(page).to have_no_button(seek_button("1:15 Site tour"))

    click_button "#{I18n.t('stored_files.details.show.show')} #{I18n.t('stored_files.details.fields.chapters')}"

    expect(page).to have_button(seek_button("0:00 Opening"), exact: true).and have_button(seek_button("1:15 Site tour"), exact: true)
    expect_aaa_in_both_themes
  end

  it "has the chapters' status region in the page, empty, before any chapter is picked" do
    video_with_chapters

    expect(find("[role='status'][aria-live='polite'][data-chapters-target='status']", visible: :all).text(:all)).to eq("")
  end

  def chapters_toggle(action) = "#{I18n.t("stored_files.details.show.#{action}")} #{I18n.t('stored_files.details.fields.chapters')}"

  it "keeps the chapter list shown through each morphing refresh the details page makes" do
    video_with_chapters

    click_button chapters_toggle(:show)
    expect(page).to have_button(seek_button("1:15 Site tour"), exact: true)
    click_button chapters_toggle(:hide)
    expect(page).to have_button(seek_button("1:15"), exact: true)
    page.execute_script(<<~JS)
      document.addEventListener("turbo:morph", () => { document.documentElement.dataset.refreshMorphed = "" }, { once: true })
      Turbo.session.refresh(location.href)
    JS
    expect(page).to have_css("html[data-refresh-morphed]:not([aria-busy='true'])")

    expect(page.evaluate_script("document.querySelector('[data-chapters-target=list]').hidden")).to be(false)
    expect(page).to have_button(seek_button("0:00"), exact: true).and have_button(seek_button("1:15"), exact: true)
  end
end
