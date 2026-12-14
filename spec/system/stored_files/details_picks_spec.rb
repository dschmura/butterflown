require "rails_helper"

# The owner's picks on a stored file's details page, read and used in a browser.
RSpec.describe "A stored file's picks on its details page", type: :system do
  include StoredFileFixtures

  def two_of_each = [ { "kind" => "video", "track" => 0 }, { "kind" => "video", "track" => 1 }, { "kind" => "audio", "track" => 0, "language" => "eng", "channels" => 2 },
                      { "kind" => "audio", "track" => 1, "language" => "fre", "channels" => 6 } ]

  def owner_on_a_video_with_two_of_each(state: "ready", failure: nil)
    switch_video_on
    video = create(:stored_file, kind: "video", state:, failure:, width: 64, height: 36, details: { "duration" => 12, "streams" => two_of_each })
    video.original.attach(io: StringIO.new("sealed"), filename: "original", content_type: "application/octet-stream")
    ready_stored_file(parent: video, workspace: video.workspace, uploader: video.uploader, slot: "poster")
    sign_in_via_form(video.uploader)
    visit stored_file_details_path(video.signed_id(purpose: :stored_file))
    video
  end

  def picks(key) = I18n.t("stored_files.details.show.picks.#{key}")

  it "offers a video's sound and picture tracks, another frame and a poster upload, passing AAA in both themes" do
    owner_on_a_video_with_two_of_each

    expect(page).to have_select(picks("audio_track.label"), selected: picks("as_uploaded"), options: [ picks("as_uploaded"), "#{I18n.t('stored_files.details.show.picks.track', count: 1)}, eng, #{picks('stereo')}",
                                                                      "#{I18n.t('stored_files.details.show.picks.track', count: 2)}, fre, #{I18n.t('stored_files.details.show.picks.channels', count: 6)}" ])
    expect(page).to have_select(picks("video_track.label"), options: [ picks("as_uploaded"), I18n.t("stored_files.details.show.picks.track", count: 1), I18n.t("stored_files.details.show.picks.track", count: 2) ])
    expect(page).to have_field(picks("poster_at.label"), type: "number", with: "1")
    expect(page).to have_field(picks("poster_upload"), type: "file")
    expect_aaa_in_both_themes
  end

  it "prepares the video again with the track the owner picks, says so in a status that takes focus, and hides the picks, passing AAA in both themes" do
    video = owner_on_a_video_with_two_of_each

    select "#{I18n.t('stored_files.details.show.picks.track', count: 2)}, fre, #{I18n.t('stored_files.details.show.picks.channels', count: 6)}", from: picks("audio_track.label")
    click_button picks("audio_track.submit")

    expect(page).to have_text(I18n.t("stored_files.details.update.track_picked"))
    expect(page).to have_css("#picks-status[role='status']", text: picks("preparing"), focused: true)
    expect(page).to have_no_select(picks("audio_track.label"))
    expect(page).to have_no_field(picks("poster_at.label"))
    expect(video.reload).to have_attributes(state: "processing", edits: { "audio_track" => 1 })
    expect_aaa_in_both_themes
  end

  it "shows a failed video's reason and its track pickers again, passing AAA in both themes" do
    owner_on_a_video_with_two_of_each(state: "failed", failure: "too_long")

    expect(page).to have_text(picks("failed.too_long"))
    expect(page).to have_select(picks("audio_track.label"))
    expect_aaa_in_both_themes
  end

  it "puts focus on a refused pick's summary, which links to the field, and the field names its error, passing AAA in both themes" do
    video = owner_on_a_video_with_two_of_each
    page.execute_script("document.querySelector(\"select[name='video_track'] option\").value = '9'")

    click_button picks("video_track.submit")

    message = I18n.t("stored_files.details.refused.video_track")
    expect(page).to have_css("[data-slot='error-summary'] [role='alert']", text: message)
    expect(page.evaluate_script("document.activeElement.dataset.slot")).to eq("error-summary")
    expect(page).to have_link(message, href: "#pick_video_track")
    expect(page).to have_css("select#pick_video_track[aria-invalid='true'][aria-describedby~='pick_video_track-error']")
    expect(page).to have_css("#pick_video_track-error", text: message)
    expect(video.reload.state).to eq("ready")
    expect_aaa_in_both_themes
  end

  def owner_on_a_recording_with_cover(shown:)
    recording = create(:stored_file, kind: "audio", state: "ready", details: { "duration" => 3 })
    ready_stored_file(parent: recording, workspace: recording.workspace, uploader: recording.uploader, slot: "cover", edits: { "shown" => shown })
    sign_in_via_form(recording.uploader)
    visit stored_file_details_path(recording.signed_id(purpose: :stored_file))
    recording
  end

  it "shows a recording's cover art hidden, shows it to readers when asked, keeping focus on the button, passing AAA in both themes both ways" do
    recording = owner_on_a_recording_with_cover(shown: false)

    expect(page).to have_xpath(XPath.descendant(:img)[XPath.attr(:alt) == picks("cover.preview")])
    expect(page).to have_text(picks("cover.hidden"))
    expect_aaa_in_both_themes
    click_button picks("cover.show")

    expect(page).to have_text(I18n.t("stored_files.details.update.cover_shown"))
    expect(page).to have_text(picks("cover.shown"))
    expect(page).to have_button(picks("cover.hide"), focused: true)
    expect(recording.children.sole.reload.edits).to eq("shown" => true)
    expect_aaa_in_both_themes
  end

  it "hides a shown cover from readers again" do
    recording = owner_on_a_recording_with_cover(shown: true)

    click_button picks("cover.hide")

    expect(page).to have_text(picks("cover.hidden"))
    expect(recording.children.sole.reload.edits).to eq("shown" => false)
  end
end
