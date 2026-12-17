require "rails_helper"

RSpec.describe "A recording's transcript", type: :request do
  include ActiveJob::TestHelper

  def page_path(route, recording) = public_send(:"stored_file_#{route}_path", recording.signed_id(purpose: :stored_file))

  def recording_of(kind, **attributes) = create(:stored_file, kind:, state: "ready", workspace: create(:workspace), **attributes)

  def captioned(video)
    perform_enqueued_jobs { video.replace_caption!(upload: StringIO.new("WEBVTT\n\n00:01.000 --> 00:02.000\nFrom captions\n"), language: "en", by: video.uploader) }.reload
  end

  it "saves what the owner writes" do
    interview = recording_of("audio")
    sign_in(interview.uploader)

    patch page_path(:transcript, interview), params: { stored_file: { transcript: "<p>Hello there.</p>" } }

    expect(response).to redirect_to(page_path(:details, interview))
    expect(flash[:notice]).to eq(I18n.t("stored_files.transcripts.update.saved"))
    expect(interview.reload.transcript.to_plain_text).to eq("Hello there.")
  end

  it "fills it from a caption, in place of what it held" do
    video = recording_of("video")
    caption = captioned(video)
    video.write_transcript!("<p>Earlier</p>", by: video.uploader)
    sign_in(video.uploader)

    patch page_path(:transcript, video), params: { caption_id: caption.id }

    expect(flash[:notice]).to eq(I18n.t("stored_files.transcripts.update.filled"))
    expect(video.reload.transcript.to_plain_text).to eq("From captions")
  end

  it "limits how often one person may save or fill one" do
    interview = recording_of("audio")
    sign_in(interview.uploader)
    allow(Rails.cache).to receive(:increment).and_return(StoredFiles::TranscriptsController::SAVES + 1)

    patch page_path(:transcript, interview), params: { stored_file: { transcript: "<p>Hello</p>" } }

    expect(response).to redirect_to(page_path(:details, interview))
    expect(flash[:alert]).to eq(I18n.t("stored_files.transcripts.update.too_often"))
    expect(interview.reload.transcript?).to be(false)
  end

  it "shows the page again with the reason and the typed text when the text holds a picture" do
    interview = recording_of("audio")
    sign_in(interview.uploader)

    patch page_path(:transcript, interview), params: { stored_file: { transcript: '<p>Typed words</p><img src="https://elsewhere.test/x.png">' } }

    expect(response).to have_http_status(:unprocessable_content)
    page = Nokogiri::HTML5(response.body)
    expect(page.at_css("#stored_file_transcript-error").text).to include(I18n.t("activerecord.errors.models.stored_file.attributes.transcript.holds_media"))
    expect(page.at_css("lexxy-editor")["value"]).to include("Typed words")
    expect(interview.reload.transcript?).to be(false)
  end

  it "is not found for a reader who may see the recording, a file that is no recording, and another video's caption" do
    workspace = create(:workspace)
    video = recording_of("video", holder: workspace, workspace:)
    elsewhere = captioned(recording_of("video", uploader: video.uploader))
    picture = recording_of("image", uploader: video.uploader)
    writing = { stored_file: { transcript: "<p>Words</p>" } }
    sign_in(video.uploader)

    statuses = [ patch(page_path(:transcript, picture), params: writing), patch(page_path(:transcript, video), params: { caption_id: elsewhere.id }) ]
    sign_in(add_member(workspace).user)
    statuses << patch(page_path(:transcript, video), params: writing)

    expect(statuses).to eq([ 404, 404, 404 ])
    expect([ video, picture ].map { it.reload.transcript? }).to eq([ false, false ])
  end

  it "keeps the transcript's words out of the request log" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    expect(filter.filter("stored_file" => { "transcript" => "<p>Private</p>" })).to eq("stored_file" => { "transcript" => "[FILTERED]" })
  end
end
