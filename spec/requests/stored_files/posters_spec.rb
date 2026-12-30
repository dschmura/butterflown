require "rails_helper"

# A video's owner uploads an image as its poster, through the slot route's checks and budget.
RSpec.describe "Uploading a video's poster", type: :request do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def upload(bytes, type) = Rack::Test::UploadedFile.new(StringIO.new(bytes), type, original_filename: "upload")

  def poster_path_for(stored_file) = stored_file_poster_path(stored_file.signed_id(purpose: :stored_file))

  def details_page_for(stored_file) = stored_file_details_path(stored_file.signed_id(purpose: :stored_file))

  def back_to(stored_file) = { "HTTP_REFERER" => "http://www.example.com#{details_page_for(stored_file)}" }

  def ready_video(workspace: create(:workspace), **attributes) = create(:stored_file, kind: "video", state: "ready", workspace:, **attributes)

  def posters_of(video) = video.children.where(slot: "poster")

  it "keeps an image its owner uploads as the video's new poster, processing, and goes back to the details page" do
    video = ready_video
    sign_in(video.uploader)

    expect {
      post poster_path_for(video), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }, headers: back_to(video)
    }.to have_enqueued_job(StoredFile::ProcessJob)

    expect(response).to redirect_to(details_page_for(video))
    expect(response).to have_http_status(:see_other)
    expect(flash[:notice]).to eq(I18n.t("stored_files.posters.create.uploaded"))
    expect(posters_of(video)).to contain_exactly(have_attributes(kind: "image", state: "processing", uploader: video.uploader, workspace: video.workspace))
    expect(posters_of(video).sole.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
  end

  it "replaces the old poster once the uploaded one is ready through the image path" do
    video = ready_video
    old_poster = video.children.create!(kind: "image", slot: "poster", state: "ready", uploader: video.uploader, workspace: video.workspace)
    sign_in(video.uploader)
    allow(StoredFile::Cleaning).to receive(:clean_image).and_call_original

    perform_enqueued_jobs(only: StoredFile::ProcessJob) do
      post poster_path_for(video), params: { file: upload(fixture_bytes("alpha.png"), "image/png") }, headers: back_to(video)
    end

    expect(StoredFile.exists?(old_poster.id)).to be(false)
    expect(posters_of(video)).to contain_exactly(have_attributes(state: "ready"))
    expect(StoredFile::Cleaning).to have_received(:clean_image).once
  end

  it "refuses bytes that are not an image, whatever the file claims to be, keeping nothing" do
    video = ready_video
    sign_in(video.uploader)

    expect {
      post poster_path_for(video), params: { file: upload(fixture_bytes("sample.pdf"), "image/png") }, headers: back_to(video)
    }.not_to change { StoredFile.count }

    expect(response).to redirect_to(details_page_for(video))
    expect(flash[:alert]).to eq(I18n.t("direct_uploads.type_not_allowed"))
  end

  it "refuses a request that carries no file" do
    video = ready_video
    sign_in(video.uploader)

    post poster_path_for(video), params: { file: "gps.jpg" }, headers: back_to(video)

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.type_not_allowed"))
    expect(posters_of(video)).to be_empty
  end

  it "takes an SVG, which processing draws by the image path's SVG rules, and holds it to the SVG limit" do
    video = ready_video
    sign_in(video.uploader)
    small = '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10"/></svg>'
    allow(StoredFiles.config.svg).to receive(:[]).and_call_original
    allow(StoredFiles.config.svg).to receive(:[]).with(:size).and_return(small.bytesize)

    post poster_path_for(video), params: { file: upload(small, "image/svg+xml") }, headers: back_to(video)
    post poster_path_for(video), params: { file: upload(small.sub("<rect", "<rect x=\"0\""), "image/svg+xml") }, headers: back_to(video)

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(small.bytesize)))
    expect(posters_of(video).sole.opened_upload.read).to eq(small)
  end

  it "refuses an image over the image limit before anything is stored" do
    video = ready_video
    sign_in(video.uploader)
    allow(StoredFiles.config.image).to receive(:[]).and_call_original
    allow(StoredFiles.config.image).to receive(:[]).with(:size).and_return(10)

    post poster_path_for(video), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }, headers: back_to(video)

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(10)))
    expect(posters_of(video)).to be_empty
  end

  it "refuses an image while the video's own workspace has images turned off, storing no bytes" do
    video = ready_video(workspace: create(:workspace, file_limits: { "image" => { "enabled" => false } }))
    sign_in(video.uploader)

    expect {
      post poster_path_for(video), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }, headers: back_to(video)
    }.not_to change { ActiveStorage::Blob.count }

    expect(flash[:alert]).to eq(StoredFiles.turned_off_sentence(:image))
    expect(posters_of(video)).to be_empty
  end

  it "holds an image to the video's own workspace's image limit" do
    video = ready_video(workspace: create(:workspace, file_limits: { "image" => { "size" => 10 } }))
    sign_in(video.uploader)

    post poster_path_for(video), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }, headers: back_to(video)

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(10)))
    expect(posters_of(video)).to be_empty
  end

  it "holds an SVG to the video's own workspace's SVG limit" do
    video = ready_video(workspace: create(:workspace, file_limits: { "svg" => { "size" => 10 } }))
    sign_in(video.uploader)
    small = '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10"/></svg>'

    post poster_path_for(video), params: { file: upload(small, "image/svg+xml") }, headers: back_to(video)

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(10)))
    expect(posters_of(video)).to be_empty
  end

  it "is not found for a reader who may see the video, for a member who may not, and for an id not signed for a stored file, keeping nothing" do
    workspace = create(:workspace)
    shared = create(:stored_file, kind: "video", state: "ready", holder: workspace, workspace:, uploader: create(:user))
    unshared = ready_video(workspace:, uploader: add_member(workspace).user)
    reader = add_member(workspace).user
    expect([ shared.visible_to?(reader), unshared.visible_to?(reader) ]).to eq([ true, false ])
    sign_in(reader)

    statuses = [ poster_path_for(shared), poster_path_for(unshared), stored_file_poster_path(shared.signed_id(purpose: :something_else)) ].map do |path|
      post path, params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
      response.status
    end

    expect(statuses).to eq([ 404, 404, 404 ])
    expect(StoredFile.where(slot: "poster")).to be_empty
  end

  it "is not found for a file that is not a ready video" do
    image = create(:stored_file, kind: "image", state: "ready")
    preparing = create(:stored_file, kind: "video", state: "processing", uploader: image.uploader)
    sign_in(image.uploader)

    statuses = [ image, preparing ].map do |stored_file|
      post poster_path_for(stored_file), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
      response.status
    end

    expect(statuses).to eq([ 404, 404 ])
    expect(StoredFile.where(slot: "poster")).to be_empty
  end

  it "counts each upload against the per-user budget and refuses past it" do
    video = ready_video
    sign_in(video.uploader)
    allow(Rails.cache).to receive(:increment).and_return(StoredFile::NewFileBudget::LIMIT + 1)

    post poster_path_for(video), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }, headers: back_to(video)

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.rate_limited"))
    expect(Rails.cache).to have_received(:increment).with(StoredFile::NewFileBudget.key_for(video.uploader), 1, anything)
    expect(posters_of(video)).to be_empty
  end

  it "refuses a poster the workspace has no room for, keeping nothing" do
    video = ready_video
    sign_in(video.uploader)
    allow(StoredFiles.config).to receive(:workspace_storage).and_return(1)

    post poster_path_for(video), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }, headers: back_to(video)

    expect(flash[:alert]).to eq(I18n.t("stored_files.storage_full"))
    expect(posters_of(video)).to be_empty
  end

  it "refuses a poster for a video in no workspace once the whole app is full" do
    video = ready_video(workspace: nil)
    sign_in(video.uploader)
    allow(StoredFiles.config).to receive(:app_storage).and_return(1)

    post poster_path_for(video), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }, headers: back_to(video)

    expect(flash[:alert]).to eq(I18n.t("stored_files.storage_full"))
    expect(posters_of(video)).to be_empty
  end

  it "takes a poster for a video in no workspace, which no workspace's limit holds" do
    video = ready_video(workspace: nil)
    sign_in(video.uploader)
    allow(StoredFiles.config).to receive(:workspace_storage).and_return(1)

    post poster_path_for(video), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }, headers: back_to(video)

    expect(posters_of(video).count).to eq(1)
  end
end
