require "rails_helper"

# The upload route every holder's slot shares, proven on TestHolder (spec/support/test_holders.rb).
RSpec.describe "Uploading into a file slot", type: :request do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def mp3_bytes = "ID3\x04\x00\x00\x00\x00\x00\x00#{"\x00" * 64}".b

  def upload(bytes, type, name = "upload") = Rack::Test::UploadedFile.new(StringIO.new(bytes), type, original_filename: name)

  def slot_path(workspace, holder, slot) = test_holder_slot_upload_path(workspace_slug: workspace.slug, test_holder_id: holder.id, slot:)

  def back = { "HTTP_REFERER" => "http://www.example.com/somewhere" }

  it "keeps an image uploaded into an image slot, waiting for the job, and goes back" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    expect {
      post slot_path(workspace, holder, "picture"), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }, headers: back
    }.to change { holder.stored_files.where(slot: "picture", state: "processing").count }.by(1)
      .and have_enqueued_job(StoredFile::ProcessJob)

    expect(response).to redirect_to("http://www.example.com/somewhere")
    expect(response).to have_http_status(:see_other)
    expect(holder.stored_files.last.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
  end

  it "keeps a recording uploaded into a recording slot" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)
    allow(StoredFile::MediaTools).to receive(:available?).and_return(true)

    expect {
      post slot_path(workspace, holder, "recording"), params: { file: upload(mp3_bytes, "audio/mpeg") }, headers: back
    }.to change { holder.stored_files.where(slot: "recording", kind: "audio").count }.by(1)
  end

  it "refuses a member the record's own edit permission does not reach, and keeps nothing" do
    workspace = create(:workspace)
    sign_in(add_member(workspace, role: :viewer).user)
    holder = TestHolder.create!(workspace:)

    expect {
      post slot_path(workspace, holder, "picture"), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
  end

  it "answers 404 to a slot the holder does not declare, and keeps nothing" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    expect {
      post slot_path(workspace, holder, "banner"), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
    }.not_to change { StoredFile.count }

    expect(response).to have_http_status(:not_found)
  end

  it "refuses a holder in another workspace, and keeps nothing" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    foreign = TestHolder.create!(workspace: create(:workspace))

    expect {
      post slot_path(workspace, foreign, "picture"), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
  end

  it "refuses bytes of a kind the slot does not take, whatever the file claims to be" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    expect {
      post slot_path(workspace, holder, "recording"), params: { file: upload(fixture_bytes("gps.jpg"), "audio/mpeg", "song.mp3") }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.type_not_allowed"))
    expect(response).to have_http_status(:see_other)
  end

  it "names a wrong kind before it weighs the size" do
    workspace = create(:workspace, file_limits: { "image" => { "size" => 1000 } })
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    post slot_path(workspace, holder, "recording"), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.type_not_allowed"))
  end

  it "refuses a request that carries no file" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    expect {
      post slot_path(workspace, holder, "picture"), params: { file: "not a file" }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.type_not_allowed"))
  end

  it "refuses a file over its limit before anything is stored" do
    workspace = create(:workspace, file_limits: { "image" => { "size" => 1000 } })
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    expect {
      post slot_path(workspace, holder, "picture"), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
    }.not_to change { [ StoredFile.count, ActiveStorage::Blob.count ] }

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(1000)))
  end

  it "holds an SVG to the SVG limit as well as the image limit" do
    workspace = create(:workspace, file_limits: { "svg" => { "size" => 10 } })
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)
    svg = '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10"/></svg>'

    expect {
      post slot_path(workspace, holder, "picture"), params: { file: upload(svg, "image/svg+xml") }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(10)))
  end

  it "refuses a file type the workspace turned off, naming it" do
    workspace = create(:workspace, file_limits: { "image" => { "enabled" => false } })
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    expect {
      post slot_path(workspace, holder, "picture"), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("stored_files.file_type_turned_off", file_type: I18n.t("stored_files.limits.file_types.image")))
  end

  it "refuses recordings while the app has no cleaner for them" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)
    allow(StoredFile::MediaTools).to receive(:available?).and_return(false)

    expect {
      post slot_path(workspace, holder, "recording"), params: { file: upload(mp3_bytes, "audio/mpeg") }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("stored_files.media_unavailable"))
  end

  def mp4_bytes = "\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom".b

  it "refuses a video in a slot that takes video while the app has video off, keeping nothing" do
    allow(StoredFiles).to receive(:config).and_return(StoredFiles.config.deep_dup.tap { it.video.enabled = false })
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)
    allow(StoredFile::MediaTools).to receive(:available?).and_return(true)

    expect {
      post slot_path(workspace, holder, "recording"), params: { file: upload(mp4_bytes, "video/mp4") }
    }.not_to change { [ StoredFile.count, ActiveStorage::Blob.count ] }

    expect(flash[:alert]).to eq(I18n.t("stored_files.file_type_turned_off_mass", file_type: I18n.t("stored_files.limits.file_types.video")))
  end

  it "keeps a video in a slot that takes video once the app turns video on, queued on stored_files_video" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)
    allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
    allow(StoredFiles.config.video).to receive(:[]).and_call_original
    allow(StoredFiles.config.video).to receive(:[]).with(:enabled).and_return(true)

    expect {
      post slot_path(workspace, holder, "recording"), params: { file: upload(mp4_bytes, "video/mp4") }, headers: back
    }.to change { holder.stored_files.where(slot: "recording", kind: "video", state: "processing").count }.by(1)
      .and have_enqueued_job(StoredFile::ProcessJob).on_queue("stored_files_video")
  end

  it "refuses a video while the app has no cleaner for it" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)
    allow(StoredFile::MediaTools).to receive(:available?).and_return(false)
    allow(StoredFiles.config.video).to receive(:[]).and_call_original
    allow(StoredFiles.config.video).to receive(:[]).with(:enabled).and_return(true)

    expect {
      post slot_path(workspace, holder, "recording"), params: { file: upload(mp4_bytes, "video/mp4") }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("stored_files.media_unavailable_video"))
  end

  it "keeps a Matroska video, whose bytes Marcel names application/x-matroska, and cleans it to a ready MP4" do
    require_media_tools("ffmpeg", "ffprobe")
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)
    allow(StoredFiles.config.video).to receive(:[]).and_call_original
    allow(StoredFiles.config.video).to receive(:[]).with(:enabled).and_return(true)
    mkv = Dir.mktmpdir("mkv") do |directory|
      path = File.join(directory, "clip.mkv")
      system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc2=s=64x36:r=10:d=1", "-c:v", "libx264", "-pix_fmt", "yuv420p", path, exception: true)
      File.binread(path)
    end

    perform_enqueued_jobs(only: StoredFile::ProcessJob) do
      post slot_path(workspace, holder, "recording"), params: { file: upload(mkv, "video/x-matroska", "clip.mkv") }, headers: back
    end

    expect(StoredFile.content_type_of_bytes(StringIO.new(mkv))).to eq("application/x-matroska")
    expect(holder.recording_file).to have_attributes(kind: "video", state: "ready", original_content_type: "application/x-matroska")
    expect(holder.recording_file.file.blob).to have_attributes(filename: ActiveStorage::Filename.new("file.mp4"), content_type: "video/mp4")
  end

  # The uploader signed in as an owner, with a holder whose recording slot takes video, and video turned on.
  def video_slot_for_an_uploader
    workspace = create(:workspace)
    uploader = sign_in_as_owner_of(workspace)
    allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
    allow(StoredFiles.config.video).to receive(:[]).and_call_original
    allow(StoredFiles.config.video).to receive(:[]).with(:enabled).and_return(true)
    [ uploader, workspace, TestHolder.create!(workspace:) ]
  end

  def videos_being_prepared(uploader, count, workspace: create(:workspace))
    Array.new(count) { create(:stored_file, uploader:, workspace:, kind: "video", state: "processing") }
  end

  def post_video(workspace, holder) = post(slot_path(workspace, holder, "recording"), params: { file: upload(mp4_bytes, "video/mp4") }, headers: back)

  it "keeps an uploader's video while fewer than the limit are being prepared" do
    uploader, workspace, holder = video_slot_for_an_uploader
    videos_being_prepared(uploader, StoredFile::VIDEOS_WAITING_LIMIT - 1)

    expect { post_video(workspace, holder) }.to change { StoredFile.where(uploader:, kind: "video").count }.by(1)
  end

  it "refuses an uploader's video once the limit are being prepared, in any workspace, before storing it" do
    uploader, workspace, holder = video_slot_for_an_uploader
    videos_being_prepared(uploader, StoredFile::VIDEOS_WAITING_LIMIT)

    expect { post_video(workspace, holder) }.not_to change { [ StoredFile.count, ActiveStorage::Blob.count ] }
    expect(flash[:alert]).to eq(I18n.t("stored_files.videos_waiting", count: StoredFile::VIDEOS_WAITING_LIMIT))
  end

  it "takes an uploader's video again once one of those being prepared is done" do
    uploader, workspace, holder = video_slot_for_an_uploader
    videos_being_prepared(uploader, StoredFile::VIDEOS_WAITING_LIMIT).first.update!(state: "failed")

    expect { post_video(workspace, holder) }.to change { StoredFile.where(uploader:, kind: "video").count }.by(1)
  end

  it "counts neither another uploader's videos nor the uploader's own recordings of sound" do
    uploader, workspace, holder = video_slot_for_an_uploader
    videos_being_prepared(create(:user), StoredFile::VIDEOS_WAITING_LIMIT, workspace:)
    Array.new(StoredFile::VIDEOS_WAITING_LIMIT) { create(:stored_file, uploader:, workspace:, kind: "audio", state: "processing") }

    expect { post_video(workspace, holder) }.to change { StoredFile.where(uploader:, kind: "video").count }.by(1)
  end

  it "counts inside the transaction that inserts the video, so two requests at once cannot both pass" do
    uploader, workspace, holder = video_slot_for_an_uploader
    outside = StoredFile.connection.open_transactions
    counted_in = []
    allow(StoredFile).to receive(:waiting_full?).and_wrap_original { |original, *args| counted_in << StoredFile.connection.open_transactions and original.call(*args) }

    post_video(workspace, holder)

    expect(counted_in).to contain_exactly(be > outside)
    expect(StoredFile.where(uploader:, kind: "video").count).to eq(1)
  end

  it "refuses a caption, which belongs to a recording and not to a slot, even where the slot names the kind" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    expect {
      post slot_path(workspace, holder, "caption"), params: { file: upload("WEBVTT\n\n", "text/vtt") }
    }.not_to change { [ StoredFile.count, ActiveStorage::Blob.count ] }

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.type_not_allowed"))
  end

  it "refuses a kind the app has turned off" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)
    allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
    allow(StoredFiles.config.audio).to receive(:[]).and_call_original
    allow(StoredFiles.config.audio).to receive(:[]).with(:enabled).and_return(false)

    expect {
      post slot_path(workspace, holder, "recording"), params: { file: upload(mp3_bytes, "audio/mpeg") }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("stored_files.file_type_turned_off_mass", file_type: I18n.t("stored_files.limits.file_types.audio")))
  end

  it "sends a refusal with no referer to the root" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    post slot_path(workspace, holder, "picture"), params: { file: "not a file" }

    expect(response).to redirect_to(root_path)
  end

  it "sends a refusal from a foreign referer to the root, never off the site" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)

    post slot_path(workspace, holder, "picture"), params: { file: "not a file" }, headers: { "HTTP_REFERER" => "https://elsewhere.example/page" }

    expect(response).to redirect_to(root_path)
  end

  it "keeps a file for a holder that belongs to no workspace, through a controller written for one" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace: nil)

    expect {
      post test_loose_holder_slot_upload_path(workspace_slug: workspace.slug, test_loose_holder_id: holder.id, slot: "picture"),
           params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
    }.to change { holder.stored_files.where(slot: "picture").count }.by(1)
  end

  it "never lets a workspace's owner fill the slot of a holder with no workspace through the workspace-scoped route" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace: nil)

    expect {
      post slot_path(workspace, holder, "picture"), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
  end

  it "sends someone not signed in to sign in, and keeps nothing" do
    workspace = create(:workspace)
    holder = TestHolder.create!(workspace:)

    expect {
      post slot_path(workspace, holder, "picture"), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
    }.not_to change { StoredFile.count }

    expect(response).to redirect_to(new_session_path)
  end

  it "counts each upload against the per-user budget and refuses past it" do
    workspace = create(:workspace)
    user = sign_in_as_owner_of(workspace)
    holder = TestHolder.create!(workspace:)
    allow(Rails.cache).to receive(:increment).and_return(StoredFile::NewFileBudget::LIMIT + 1)

    expect {
      post slot_path(workspace, holder, "picture"), params: { file: upload(fixture_bytes("gps.jpg"), "image/jpeg") }
    }.not_to change { StoredFile.count }

    expect(flash[:alert]).to eq(I18n.t("direct_uploads.rate_limited"))
    expect(Rails.cache).to have_received(:increment).with(StoredFile::NewFileBudget.key_for(user), 1, anything)
  end

  describe "when the workspace has no room left" do
    def leave_no_room = allow(StoredFiles.config).to receive(:workspace_storage).and_return(1)

    it "refuses the file, says why, and keeps the one already there" do
      workspace = create(:workspace)
      sign_in_as_owner_of(workspace)
      holder = TestHolder.create!(workspace:)
      current = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))
      leave_no_room

      post slot_path(workspace, holder, "picture"), params: { file: upload(fixture_bytes("alpha.png"), "image/png") }, headers: back

      expect(response).to redirect_to("http://www.example.com/somewhere")
      expect(flash[:alert]).to eq(I18n.t("stored_files.storage_full"))
      expect(holder.stored_files.reload).to contain_exactly(current)
    end

    it "says a file is too large for its slot before saying there is no room" do
      workspace = create(:workspace)
      sign_in_as_owner_of(workspace)
      holder = TestHolder.create!(workspace:)
      allow(StoredFiles.config.image).to receive(:[]).and_call_original
      allow(StoredFiles.config.image).to receive(:[]).with(:size).and_return(10)
      leave_no_room

      post slot_path(workspace, holder, "picture"), params: { file: upload(fixture_bytes("alpha.png"), "image/png") }, headers: back

      expect(flash[:alert]).to include("smaller than")
    end
  end
end
