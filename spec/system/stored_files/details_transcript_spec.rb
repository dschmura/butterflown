require "rails_helper"

# A recording's transcript on its details page, written and filled in a browser.
RSpec.describe "A recording's transcript on its details page", type: :system do
  include ActiveJob::TestHelper

  def transcript(key) = I18n.t("stored_files.details.transcript.#{key}")

  def open_details_of(recording)
    sign_in_via_form(recording.uploader)
    visit stored_file_details_path(recording.signed_id(purpose: :stored_file))
    recording
  end

  def edited_text = find("lexxy-editor [contenteditable='true']")

  it "is written in an editor that takes no files, saved, and drawn again, passing AAA in both themes" do
    interview = open_details_of(create(:stored_file, kind: "audio", state: "ready", workspace: create(:workspace), details: { "duration" => 3 }))
    expect(page).to have_css("lexxy-toolbar button[name='bold']")
    expect(page).to have_no_css("lexxy-toolbar button[name='file'], lexxy-toolbar button[name='image']")
    expect_aaa_in_both_themes

    edited_text.click.send_keys("Hello there.")
    click_button transcript("save")

    expect(page).to have_text(I18n.t("stored_files.transcripts.update.saved"))
    expect(page).to have_css("h2", text: transcript("heading"), focused: true)
    expect(edited_text).to have_text("Hello there.")
    expect(interview.reload.transcript.to_plain_text).to eq("Hello there.")
    expect_aaa_in_both_themes
  end

  it "fills from the video's captions once the owner confirms, and draws their words in the editor" do
    video = create(:stored_file, kind: "video", state: "ready", workspace: create(:workspace), width: 64, height: 36, details: { "duration" => 3 })
    perform_enqueued_jobs { video.replace_caption!(upload: StringIO.new("WEBVTT\n\n00:01.000 --> 00:02.000\nFrom captions\n"), language: "en", by: video.uploader) }
    open_details_of(video)

    accept_confirm(transcript("fill_confirm")) { click_button "#{transcript('fill')} English" }

    expect(page).to have_text(I18n.t("stored_files.transcripts.update.filled"))
    expect(edited_text).to have_text("From captions")
  end
end
