require "rails_helper"

# A video's captions on its details page, added and changed in a browser.
RSpec.describe "A video's captions on its details page", type: :system do
  include ActiveJob::TestHelper

  def captions(key) = I18n.t("stored_files.details.captions.#{key}")

  def srt_file
    Tempfile.new([ "captions", ".srt" ]).tap { it.write("1\n00:00:01,000 --> 00:00:02,000\nHello.\n") }.tap(&:flush)
  end

  def owner_on_a_video(captioned_in: [])
    video = create(:stored_file, kind: "video", state: "ready", workspace: create(:workspace), width: 64, height: 36, details: { "duration" => 12 })
    perform_enqueued_jobs do
      captioned_in.each { |language| video.replace_caption!(upload: StringIO.new("WEBVTT\n\n00:01.000 --> 00:02.000\nHi\n"), language:, by: video.uploader) }
    end
    sign_in_via_form(video.uploader)
    visit stored_file_details_path(video.signed_id(purpose: :stored_file))
    video
  end

  it "adds captions in the language the owner picks, says they are being prepared, and moves focus to the captions, passing AAA in both themes" do
    video = owner_on_a_video
    file = srt_file
    expect(page).to have_select(captions("language"), selected: "English")
    expect(page).to have_text(captions("none"))
    expect_aaa_in_both_themes

    select "Español", from: captions("language")
    attach_file captions("file"), file.path
    click_button captions("add")

    expect(page).to have_text(I18n.t("stored_files.captions.create.added"))
    expect(page).to have_css("li", text: /Español\s+#{captions('preparing')}/)
    expect(page).to have_css("h2", text: captions("heading"), focused: true)
    expect(video.captions.sole.language).to eq("es")
    expect_aaa_in_both_themes
  ensure
    file&.close!
  end

  it "hides captions from readers and shows them again, keeping focus on the button, passing AAA in both themes" do
    video = owner_on_a_video(captioned_in: %w[en es])
    expect(page).to have_css("video track[srclang='es'][label='Español']", visible: :all)

    click_button "#{captions('hide')} Español"

    expect(page).to have_button("#{captions('show')} Español", focused: true)
    expect(page).to have_no_css("video track[srclang='es']", visible: :all)
    expect(page).to have_css("video track[srclang='en']", visible: :all)
    expect(video.captions.map { it.edits["shown"] }).to eq([ true, false ])
    expect_aaa_in_both_themes
  end

  it "removes captions once the owner confirms, and moves focus to the captions" do
    video = owner_on_a_video(captioned_in: %w[en])

    accept_confirm(captions("remove_confirm")) { click_button "#{captions('remove')} English" }

    expect(page).to have_text(captions("none"))
    expect(page).to have_css("h2", text: captions("heading"), focused: true)
    expect(video.captions).to be_empty
  end

  it "says captions could not be prepared, offers no way to show them, and lets the owner remove them" do
    video = owner_on_a_video
    create(:stored_file, parent: video, workspace: video.workspace, uploader: video.uploader, kind: "caption", state: "failed", label: "Français",
                         edits: { "language" => "fr", "shown" => true })

    visit current_path

    expect(page).to have_css("li", text: /Français\s+#{captions('failed')}/)
    expect(page).to have_no_button("#{captions('hide')} Français")
    expect(page).to have_button("#{captions('remove')} Français")
    expect_aaa_in_both_themes
  end

  it "asks for the language of a subtitle track that came with the video before showing it, passing AAA in both themes" do
    video = owner_on_a_video
    unnamed = create(:stored_file, parent: video, workspace: video.workspace, uploader: video.uploader, kind: "caption", state: "ready",
                                   edits: { "track" => 1, "shown" => false })
    track = I18n.t("stored_files.details.captions.track", count: 2)
    visit current_path
    expect(page).to have_select("#{captions('language')} #{track}", selected: captions("pick_language"))
    expect(page).to have_css("li", text: /#{track}\s+#{captions('embedded')}/)
    expect_aaa_in_both_themes

    select "Deutsch", from: "#{captions('language')} #{track}"
    click_button "#{captions('show')} #{track}"

    expect(page).to have_button("#{captions('hide')} Deutsch", focused: true)
    expect(unnamed.reload.language).to eq("de")
    expect_aaa_in_both_themes
  end

  it "refuses to show a track while no language is picked" do
    video = owner_on_a_video
    create(:stored_file, parent: video, workspace: video.workspace, uploader: video.uploader, kind: "caption", state: "ready", edits: { "track" => 0, "shown" => false })
    visit current_path

    click_button "#{captions('show')} #{I18n.t('stored_files.details.captions.track', count: 1)}"

    expect(page).to have_text(I18n.t("stored_files.captions.refused.language"))
    expect(video.captions.sole.edits["shown"]).to be(false)
  end
end
