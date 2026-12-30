require "rails_helper"

RSpec.describe "A video's captions", type: :request do
  include ActiveJob::TestHelper

  def srt = "1\n00:00:01,000 --> 00:00:02,000\nHello.\n"

  def upload(bytes = srt) = Rack::Test::UploadedFile.new(StringIO.new(bytes), "application/octet-stream", original_filename: "upload.srt")

  def path_to(route, stored_file, *rest) = public_send(:"#{route}_path", stored_file.signed_id(purpose: :stored_file), *rest)

  def back_to(video) = { "HTTP_REFERER" => "http://www.example.com#{path_to(:stored_file_details, video)}" }

  def video_under(file_limits = {}, **attributes)
    create(:stored_file, kind: "video", state: "ready", workspace: create(:workspace, file_limits:), **attributes)
  end

  def post_caption(video, file: upload, language: "en") = post(path_to(:stored_file_captions, video), params: { file:, language: }, headers: back_to(video))

  def captioned_video(**attributes)
    video = video_under(**attributes)
    caption = perform_enqueued_jobs { video.replace_caption!(upload: StringIO.new(srt), language: "en", by: video.uploader) }
    [ video, caption.reload ]
  end

  def alert(key) = I18n.t("stored_files.captions.refused.#{key}")

  it "keeps an SRT its owner adds, and serves it as WebVTT once it is ready" do
    video = video_under
    sign_in(video.uploader)

    perform_enqueued_jobs(only: StoredFile::ProcessJob) { post_caption(video) }

    expect(response).to redirect_to(path_to(:stored_file_details, video))
    expect(response).to have_http_status(:see_other)
    expect(flash[:notice]).to eq(I18n.t("stored_files.captions.create.added"))
    get path_to(:stored_file, video.captions.sole)
    expect(response.media_type).to eq("text/vtt")
    expect(response.body).to eq("WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHello.\n")
  end

  it "refuses a file it can read no caption from, one in an older encoding, and a request with no file, keeping nothing" do
    video = video_under
    sign_in(video.uploader)

    alerts = [ upload("No cue here."), upload(srt.sub("Hello", "Caf\xE9".b)), "captions.srt" ].map do |file|
      post_caption(video, file:)
      flash[:alert]
    end

    expect(alerts).to eq([ alert("unreadable"), alert("unreadable"), alert("unreadable") ])
    expect(video.captions).to be_empty
    expect(ActiveStorage::Blob.count).to eq(0)
  end

  it "refuses a language it does not list, keeping nothing" do
    video = video_under
    sign_in(video.uploader)

    post_caption(video, language: "xx")

    expect(flash[:alert]).to eq(I18n.t("stored_files.captions.refused.language"))
    expect(video.captions).to be_empty
  end

  it "refuses captions while the video's workspace has them turned off, and one over the workspace's size" do
    turned_off = video_under({ "caption" => { "enabled" => false } })
    small = video_under({ "caption" => { "size" => 10 } }, uploader: turned_off.uploader)
    sign_in(turned_off.uploader)

    alerts = [ turned_off, small ].map do |video|
      post_caption(video)
      flash[:alert]
    end

    expect(alerts).to eq([ StoredFiles.turned_off_sentence(:caption),
                           I18n.t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(10)) ])
    expect(StoredFile.where(kind: "caption")).to be_empty
  end

  it "reads nothing of a file over the limit" do
    video = video_under({ "caption" => { "size" => 10 } })
    sign_in(video.uploader)
    allow(StoredFile::CaptionCleaning).to receive(:clean)

    post_caption(video)

    expect(StoredFile::CaptionCleaning).not_to have_received(:clean)
  end

  it "counts each caption against the per-user budget and refuses past it" do
    video = video_under
    sign_in(video.uploader)
    allow(Rails.cache).to receive(:increment).and_return(StoredFile::NewFileBudget::LIMIT + 1)

    post_caption(video)

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.rate_limited"))
    expect(video.captions).to be_empty
  end

  it "hides a caption from readers and shows it again" do
    video, caption = captioned_video
    sign_in(video.uploader)

    patch path_to(:stored_file_caption, video, caption), params: { shown: "false" }

    expect(response).to redirect_to(path_to(:stored_file_details, video))
    expect(flash[:notice]).to eq(I18n.t("stored_files.captions.update.hidden"))
    expect(video.player_children.captions).to be_empty
    patch path_to(:stored_file_caption, video, caption), params: { shown: "true" }
    expect(flash[:notice]).to eq(I18n.t("stored_files.captions.update.shown"))
    expect(video.player_children.captions).to eq([ caption ])
  end

  it "asks for a language before it shows a caption that has none" do
    video, caption = captioned_video
    caption.update!(label: nil, edits: { "track" => 0, "shown" => false })
    sign_in(video.uploader)

    patch path_to(:stored_file_caption, video, caption), params: { shown: "true", language: "" }

    expect(response).to redirect_to(path_to(:stored_file_details, video))
    expect(flash[:alert]).to eq(I18n.t("stored_files.captions.refused.language"))
    patch path_to(:stored_file_caption, video, caption), params: { shown: "true", language: "de" }
    expect(caption.reload).to have_attributes(label: "Deutsch", edits: { "track" => 0, "language" => "de", "shown" => true })
  end

  it "removes a caption and its bytes" do
    video, caption = captioned_video
    sign_in(video.uploader)

    perform_enqueued_jobs { delete path_to(:stored_file_caption, video, caption) }

    expect(response).to redirect_to(path_to(:stored_file_details, video))
    expect(flash[:notice]).to eq(I18n.t("stored_files.captions.destroy.removed"))
    expect(video.captions).to be_empty
    expect(ActiveStorage::Blob.count).to eq(0)
  end

  it "is not found for a reader who may see the video, who still reads its captions" do
    workspace = create(:workspace)
    video, caption = captioned_video(holder: workspace, workspace:)
    reader = add_member(workspace).user
    sign_in(reader)

    statuses = [
      post_caption(video),
      patch(path_to(:stored_file_caption, video, caption), params: { shown: "false" }),
      delete(path_to(:stored_file_caption, video, caption)),
      get(path_to(:stored_file, caption))
    ]

    expect(statuses).to eq([ 404, 404, 404, 200 ])
    expect(video.captions.sole.edits["shown"]).to be(true)
  end

  it "does not serve a caption to someone who may not see its video" do
    _, caption = captioned_video
    sign_in(create(:user))

    get path_to(:stored_file, caption)

    expect(response).to have_http_status(:not_found)
  end

  it "is not found for a caption of another video, a child that is no caption, a file that is no ready video, and an id signed for something else" do
    video, = captioned_video
    _, elsewhere = captioned_video(uploader: video.uploader)
    poster = create(:stored_file, parent: video, workspace: video.workspace, uploader: video.uploader, slot: "poster", state: "ready")
    image = create(:stored_file, state: "ready", uploader: video.uploader)
    sign_in(video.uploader)

    statuses = [
      delete(path_to(:stored_file_caption, video, elsewhere)),
      delete(path_to(:stored_file_caption, video, poster)),
      post_caption(image),
      post(stored_file_captions_path(video.signed_id(purpose: :something_else)), params: { file: upload, language: "en" })
    ]

    expect(statuses).to eq([ 404, 404, 404, 404 ])
    expect(StoredFile.exists?(elsewhere.id) && StoredFile.exists?(poster.id)).to be(true)
  end

  it "refuses captions the workspace has no room for, keeping nothing" do
    video = video_under
    sign_in(video.uploader)
    allow(StoredFiles.config).to receive(:workspace_storage).and_return(1)

    post_caption(video)

    expect(flash[:alert]).to eq(I18n.t("stored_files.storage_full"))
    expect(video.captions).to be_empty
  end
end
