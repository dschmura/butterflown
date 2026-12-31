# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Project stored file uploads", type: :request do
  include StoredFileFixtures

  # Whether recordings can be cleaned depends on the machine; the refusal examples stub it false themselves.
  def media_tools_available = allow(StoredFile::MediaTools).to receive(:available?).and_return(true)

  def project_with(role:)
    media_tools_available
    project = create(:project)
    user = create(:user)
    add_member(project.workspace, user: user)
    create(:project_membership, project: project, user: user, role: role)
    [ user, project ]
  end

  def checksum_of(bytes) = OpenSSL::Digest::MD5.base64digest(bytes)

  def upload(project, **overrides)
    post workspace_project_stored_file_uploads_path(project.workspace, project),
         params: { blob: { filename: "photo.png", byte_size: 1.megabyte, checksum: checksum_of("photo bytes"),
                           content_type: "image/png" }.merge(overrides) }
  end

  def send_to_answered_address(bytes)
    sending = response.parsed_body.fetch("direct_upload")
    put sending["url"], params: bytes, headers: sending["headers"]
  end

  def expect_no_blob_or_stored_file_created
    counts = -> { [ ActiveStorage::Blob.count, StoredFile.count ] }
    expect { yield }.not_to change(&counts)
  end

  it "creates a waiting image held by the uploader and workspace, with no blob, and answers its attachable_sgid" do
    user, project = project_with(role: "editor")
    sign_in(user)

    expect { upload(project) }.not_to change(ActiveStorage::Blob, :count)

    stored_file = StoredFile.sole
    expect(stored_file).to have_attributes(state: "waiting", kind: "image", uploader: user, workspace: project.workspace)
    expect(stored_file).to be_awaiting_upload
    expect(response.parsed_body["attachable_sgid"]).to eq(stored_file.attachable_sgid)
  end

  it "opens the editor, and refuses a recording as turned off, for a fork whose own limits file has no recording sections" do
    user, project = project_with(role: "editor")
    resource = create(:resource, project:, created_by: user, resourceable: create(:document))
    sections = Rails.application.config_for(:stored_files).except(:audio, :video, :caption)
    allow(Rails.application).to receive(:config_for).with(:stored_files).and_return(sections)
    allow(StoredFiles).to receive(:config).and_return(StoredFiles.load_config)
    sign_in(user)

    get edit_workspace_project_resource_path(project.workspace, project, resource)
    expect(response).to have_http_status(:ok)

    expect_no_blob_or_stored_file_created { upload(project, filename: "talk.mp3", content_type: "audio/mpeg") }
    expect(response.parsed_body["error"]).to eq(StoredFiles.turned_off_sentence(:audio))
  end

  it "answers the preview path and the stored file's signed id" do
    user, project = project_with(role: "editor")
    sign_in(user)

    upload(project)

    stored_file = StoredFile.last
    signed_id = response.parsed_body["signed_id"]
    expect(StoredFile.find_signed(signed_id, purpose: :stored_file)).to eq(stored_file)
    expect(response.parsed_body["url"]).to eq(stored_file_preview_path(signed_id))
  end

  it "answers what the editor reads and nothing else: no blob's id, key or service" do
    user, project = project_with(role: "editor")
    sign_in(user)

    upload(project, filename: "board-minutes.pdf", content_type: "application/pdf", byte_size: 2.megabytes)

    answer = response.parsed_body
    expect(answer.keys).to contain_exactly("attachable_sgid", "signed_id", "url", "filename", "content_type", "byte_size", "previewable", "direct_upload")
    expect(answer).to include("filename" => "upload", "content_type" => "application/pdf", "byte_size" => 2.megabytes, "previewable" => false)
  end

  it "answers the app's own address for the bytes, signed with what was declared" do
    user, project = project_with(role: "editor")
    sign_in(user)

    upload(project, byte_size: 11)

    address = URI.parse(response.parsed_body.dig("direct_upload", "url"))
    declared = StoredFile::DeclaredUpload.from_token(Rack::Utils.parse_query(address.query)["token"])
    expect(address.path).to eq(stored_file_upload_path)
    expect(declared).to have_attributes(stored_file_id: StoredFile.sole.id, byte_size: 11, checksum: checksum_of("photo bytes"))
    expect(response.parsed_body.dig("direct_upload", "headers")).to eq("Content-Type" => "image/png")
  end

  it "takes the bytes the stock client then sends to that address, sealed" do
    user, project = project_with(role: "editor")
    sign_in(user)
    upload(project, byte_size: 11)

    send_to_answered_address("photo bytes")

    expect(response).to have_http_status(:no_content)
    expect(StoredFile.sole.opened_upload.read).to eq("photo bytes")
  end

  it "drops an upload that arrives after its file was claimed, which then fails as having none" do
    user, project = project_with(role: "editor")
    document = create(:resource, project:, created_by: user, resourceable: create(:document)).resourceable
    sign_in(user)
    upload(project, byte_size: 11)
    address = response.parsed_body
    document.write(%(<action-text-attachment sgid="#{address["attachable_sgid"]}"></action-text-attachment>), by: user, workspace: project.workspace)

    send_to_answered_address("photo bytes")
    StoredFile.sole.then { it.process(it.revision) }

    expect(response).to have_http_status(:conflict)
    expect(StoredFile.sole).to have_attributes(state: "failed", failure: "no_upload", holder: document)
  end

  it "accepts an image declared at the configured image size" do
    user, project = project_with(role: "editor")
    sign_in(user)

    upload(project, byte_size: StoredFiles.config.image[:size])

    expect(response).to have_http_status(:ok)
  end

  it "refuses an image over the configured size, creating nothing" do
    user, project = project_with(role: "editor")
    sign_in(user)

    expect_no_blob_or_stored_file_created { upload(project, byte_size: StoredFiles.config.image[:size] + 1) }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body["error"]).to eq(
      I18n.t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(StoredFiles.config.image[:size]))
    )
  end

  describe "a size or checksum the app can't hold the bytes to" do
    { "a negative size" => { byte_size: -1 }, "no size" => { byte_size: nil }, "a blank size" => { byte_size: "" }, "a size in words" => { byte_size: "ten" },
      "a size with a unit" => { byte_size: "5 MB" }, "a fractional size" => { byte_size: "1.5" },
      "no checksum" => { checksum: nil }, "a blank checksum" => { checksum: "" }, "a short checksum" => { checksum: "abc123==" },
      "a checksum of another length" => { checksum: OpenSSL::Digest::SHA256.base64digest("photo bytes") },
      "a checksum with a line after it" => { checksum: "#{OpenSSL::Digest::MD5.base64digest("photo bytes")}\nx" } }.each do |what, declared|
      it "refuses #{what}, creating nothing" do
        user, project = project_with(role: "editor")
        sign_in(user)

        expect_no_blob_or_stored_file_created { upload(project, **declared) }

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["error"]).to eq(I18n.t("direct_uploads.not_described"))
      end
    end

    it "refuses them left out altogether, as a JSON client would" do
      user, project = project_with(role: "editor")
      sign_in(user)

      expect_no_blob_or_stored_file_created do
        post workspace_project_stored_file_uploads_path(project.workspace, project), params: { blob: { filename: "photo.png", content_type: "image/png" } }, as: :json
      end

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "still answers a type the route never takes, and a size over the limit, as it always has" do
      user, project = project_with(role: "editor")
      sign_in(user)

      upload(project, content_type: "application/zip", byte_size: nil, checksum: nil)
      wrong_type = response.parsed_body["error"]
      upload(project, byte_size: StoredFiles.config.image[:size] + 1, checksum: "abc123==")

      expect(wrong_type).to eq(I18n.t("direct_uploads.type_not_allowed"))
      expect(response.parsed_body["error"]).to start_with("Files must be smaller than")
    end

    it "takes an empty file, which processing refuses" do
      user, project = project_with(role: "editor")
      sign_in(user)

      upload(project, byte_size: 0, checksum: checksum_of(""))

      expect(response).to have_http_status(:ok)
    end
  end

  it "creates a waiting PDF held by the uploader and workspace, and answers as it does for an image" do
    user, project = project_with(role: "editor")
    sign_in(user)

    upload(project, filename: "board-minutes.pdf", content_type: "application/pdf")

    stored_file = StoredFile.last
    signed_id = response.parsed_body["signed_id"]
    expect(stored_file).to have_attributes(state: "waiting", kind: "pdf", uploader: user, workspace: project.workspace)
    expect(response.parsed_body).to include("attachable_sgid" => stored_file.attachable_sgid, "url" => stored_file_preview_path(signed_id))
    expect(StoredFile.find_signed(signed_id, purpose: :stored_file)).to eq(stored_file)
    expect(response.body).not_to include("board-minutes")
  end

  it "accepts a PDF declared at the configured PDF size" do
    user, project = project_with(role: "editor")
    sign_in(user)

    upload(project, filename: "a.pdf", content_type: "application/pdf", byte_size: StoredFiles.config.pdf[:size])

    expect(response).to have_http_status(:ok)
    expect(StoredFile.last).to have_attributes(kind: "pdf", state: "waiting")
  end

  it "refuses a PDF over the configured PDF size, creating nothing" do
    user, project = project_with(role: "editor")
    sign_in(user)

    expect_no_blob_or_stored_file_created { upload(project, filename: "a.pdf", content_type: "application/pdf", byte_size: StoredFiles.config.pdf[:size] + 1) }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body["error"]).to eq(
      I18n.t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(StoredFiles.config.pdf[:size]))
    )
  end

  it "accepts an SVG declared at the SVG size as an image" do
    user, project = project_with(role: "editor")
    sign_in(user)

    upload(project, filename: "a.svg", content_type: "image/svg+xml", byte_size: StoredFiles.config.svg[:size])

    expect(response).to have_http_status(:ok)
    expect(StoredFile.last).to have_attributes(kind: "image", state: "waiting")
  end

  it "refuses an SVG over the SVG size but under the image size, creating nothing" do
    user, project = project_with(role: "editor")
    sign_in(user)

    expect_no_blob_or_stored_file_created { upload(project, filename: "a.svg", content_type: "image/svg+xml", byte_size: StoredFiles.config.svg[:size] + 1) }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body["error"]).to eq(
      I18n.t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(StoredFiles.config.svg[:size]))
    )
  end

  it "still accepts a PNG between the SVG size and the image size" do
    user, project = project_with(role: "editor")
    sign_in(user)

    upload(project, byte_size: StoredFiles.config.svg[:size] + 1)

    expect(response).to have_http_status(:ok)
    expect(StoredFile.last).to have_attributes(kind: "image")
  end

  it "refuses an upload past the writer's new-file budget" do
    user, project = project_with(role: "editor")
    sign_in(user)
    allow(Rails.cache).to receive(:increment).and_return(StoredFile::NewFileBudget::LIMIT + 1)

    upload(project)

    expect(response).to have_http_status(:too_many_requests)
  end

  it "lets a project creator upload" do
    user, project = project_with(role: "creator")
    sign_in(user)

    expect { upload(project) }.to change { StoredFile.count }.by(1)
  end

  it "refuses a project viewer, creating nothing" do
    user, project = project_with(role: "viewer")
    sign_in(user)

    expect_no_blob_or_stored_file_created { upload(project) }

    expect(response).to redirect_to(workspace_path(project.workspace))
    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
  end

  it "refuses a workspace member outside the project, creating nothing" do
    project = create(:project)
    user = add_member(project.workspace).user
    sign_in(user)

    expect_no_blob_or_stored_file_created { upload(project) }

    expect(response).to redirect_to(workspace_path(project.workspace))
    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
  end

  it "refuses someone outside the workspace, creating nothing" do
    project = create(:project)
    sign_in(create(:user))

    expect_no_blob_or_stored_file_created { upload(project) }

    expect(response).to redirect_to(workspaces_path)
    expect(flash[:alert]).to eq(I18n.t("workspaces.not_found"))
  end

  it "sends a signed-out visitor to sign in, creating nothing" do
    project = create(:project)

    expect_no_blob_or_stored_file_created { upload(project) }

    expect(response).to redirect_to(new_session_path)
  end

  it "states the types and sizes it enforces, for the editor to read" do
    media_tools_available
    project = create(:project)

    limits = Workspaces::Projects::StoredFileUploadsController.editor_limits(project.workspace)

    expect(limits[:types]).to match_array(ApplicationRecord::IMAGE_CONTENT_TYPES + %w[application/pdf image/svg+xml] +
                                        StoredFile::AUDIO_CONTENT_TYPES + StoredFile::AUDIO_TYPE_ALIASES.keys + StoredFile::VIDEO_CONTENT_TYPES)
    expect(limits.slice(:image, :pdf, :svg, :audio, :video))
      .to eq(%i[image pdf svg audio video].index_with { StoredFiles.config[it][:size] })
  end

  it "refuses a PDF one byte over the size it states to the editor" do
    user, project = project_with(role: "editor")
    stated = Workspaces::Projects::StoredFileUploadsController.editor_limits(project.workspace)[:pdf]
    sign_in(user)

    upload(project, content_type: "application/pdf", byte_size: stated + 1)

    expect(response).to have_http_status(:unprocessable_content)
  end

  it "refuses an image one byte over the size it states to the editor" do
    user, project = project_with(role: "editor")
    stated = Workspaces::Projects::StoredFileUploadsController.editor_limits(project.workspace)[:image]
    sign_in(user)

    upload(project, content_type: "image/png", byte_size: stated + 1)

    expect(response).to have_http_status(:unprocessable_content)
  end

  describe "a recording" do
    it "creates a waiting audio file for an MP3 declared audio/mpeg, named upload in the answer" do
      user, project = project_with(role: "editor")
      sign_in(user)

      upload(project, filename: "standup.mp3", content_type: "audio/mpeg", byte_size: 3.megabytes)

      stored_file = StoredFile.last
      expect(response).to have_http_status(:ok)
      expect(stored_file).to have_attributes(state: "waiting", kind: "audio", uploader: user, workspace: project.workspace)
      expect(response.parsed_body["filename"]).to eq("upload")
      expect(response.body).not_to include("standup")
    end

    it "creates a waiting audio file for a WAV declared audio/wav, answered under the type Marcel knows" do
      user, project = project_with(role: "editor")
      sign_in(user)

      upload(project, filename: "take.wav", content_type: "audio/wav", byte_size: 3.megabytes)

      expect(response).to have_http_status(:ok)
      expect(StoredFile.last).to have_attributes(kind: "audio", state: "waiting")
      expect(response.parsed_body["content_type"]).to eq("audio/x-wav")
    end

    StoredFile::AUDIO_TYPE_ALIASES.each do |declared, canonical|
      it "answers a recording a browser declares as #{declared} under #{canonical}" do
        user, project = project_with(role: "editor")
        sign_in(user)

        upload(project, filename: "a", content_type: declared, byte_size: 1.kilobyte)

        expect(StoredFile.last).to have_attributes(kind: "audio", state: "waiting")
        expect(response.parsed_body["content_type"]).to eq(canonical)
      end
    end

    it "refuses a recording with the media-unavailable message, writing no blob, when nothing can clean it" do
      user, project = project_with(role: "editor")
      sign_in(user)
      allow(StoredFile::MediaTools).to receive(:available?).and_return(false)

      expect_no_blob_or_stored_file_created { upload(project, content_type: "audio/mpeg", byte_size: 1.kilobyte) }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.media_unavailable"))
    end

    it "still takes an image when nothing can clean a recording" do
      user, project = project_with(role: "editor")
      sign_in(user)
      allow(StoredFile::MediaTools).to receive(:available?).and_return(false)

      upload(project, byte_size: 1.kilobyte)

      expect(StoredFile.last).to have_attributes(kind: "image")
    end

    it "leaves audio out of the editor's types, sized 0, when nothing can clean a recording" do
      project = create(:project)
      allow(StoredFile::MediaTools).to receive(:available?).and_return(false)

      limits = Workspaces::Projects::StoredFileUploadsController.editor_limits(project.workspace)

      expect(limits[:types]).not_to include("audio/mpeg", "audio/wav")
      expect(limits[:audio]).to eq(0)
    end

    it "accepts a recording declared at the configured audio size" do
      user, project = project_with(role: "editor")
      sign_in(user)

      upload(project, content_type: "audio/mpeg", byte_size: StoredFiles.config.audio[:size])

      expect(response).to have_http_status(:ok)
    end

    it "refuses a recording declared over 100 MB, creating nothing" do
      user, project = project_with(role: "editor")
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, content_type: "audio/wav", byte_size: 100.megabytes + 1) }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to eq(I18n.t("direct_uploads.too_large", max: "100 MB"))
    end

    it "answers the turned-off refusal with the audio label when the workspace turned audio off" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "audio" => { "enabled" => false } })
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, content_type: "audio/x-m4a", byte_size: 1.kilobyte) }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.file_type_turned_off_mass", file_type: "Audio"))
    end

    it "takes a PNG still when audio alone is off" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "audio" => { "enabled" => false } })
      sign_in(user)

      upload(project, byte_size: 1.kilobyte)

      expect(StoredFile.last).to have_attributes(kind: "image")
    end

    it "leaves audio out of the editor's types and sizes it 0 when the workspace turned audio off" do
      media_tools_available
      project = create(:project)
      project.workspace.update!(file_limits: { "audio" => { "enabled" => false } })

      limits = Workspaces::Projects::StoredFileUploadsController.editor_limits(project.workspace)

      expect(limits[:types]).not_to include("audio/mpeg", "audio/wav")
      expect(limits[:audio]).to eq(0)
    end

    it "states the workspace's lowered audio size to the editor, and the route refuses one byte over it" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "audio" => { "size" => 2_000_000 } })
      sign_in(user)

      stated = Workspaces::Projects::StoredFileUploadsController.editor_limits(project.workspace)[:audio]
      upload(project, content_type: "audio/mpeg", byte_size: stated + 1)

      expect(stated).to eq(2_000_000)
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "a video" do
    def videos_waiting_for(user, project) = StoredFile::VIDEOS_WAITING_LIMIT.times { create(:stored_file, kind: "video", uploader: user, workspace: project.workspace, state: "processing") }

    it "creates a waiting video for an MP4 declared video/mp4, named upload in the answer, while the app has video on" do
      user, project = project_with(role: "editor")
      switch_video_on
      sign_in(user)

      upload(project, filename: "walkthrough.mp4", content_type: "video/mp4", byte_size: 30.megabytes)

      stored_file = StoredFile.last
      expect(response).to have_http_status(:ok)
      expect(stored_file).to have_attributes(state: "waiting", kind: "video", uploader: user, workspace: project.workspace)
      expect(response.parsed_body["filename"]).to eq("upload")
      expect(response.body).not_to include("walkthrough")
    end

    it "creates a waiting video for a MOV declared video/quicktime" do
      user, project = project_with(role: "editor")
      switch_video_on
      sign_in(user)

      upload(project, filename: "clip.mov", content_type: "video/quicktime", byte_size: 1.megabyte)

      expect(StoredFile.last).to have_attributes(kind: "video", state: "waiting")
    end

    it "refuses a video with the turned-off refusal naming video while the app has video off, creating nothing" do
      switch_video_off
      user, project = project_with(role: "editor")
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, content_type: "video/mp4", byte_size: 1.kilobyte) }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.file_type_turned_off_mass", file_type: I18n.t("stored_files.limits.file_types.video")))
    end

    it "refuses a video with the media-unavailable message, writing no blob, when nothing can clean it" do
      user, project = project_with(role: "editor")
      switch_video_on
      sign_in(user)
      allow(StoredFile::MediaTools).to receive(:available?).and_return(false)

      expect_no_blob_or_stored_file_created { upload(project, content_type: "video/mp4", byte_size: 1.kilobyte) }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.media_unavailable_video"))
    end

    it "refuses a video type it does not take as not allowed" do
      user, project = project_with(role: "editor")
      switch_video_on
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, content_type: "video/x-msvideo", byte_size: 1.kilobyte) }

      expect(response.parsed_body["error"]).to eq(I18n.t("direct_uploads.type_not_allowed"))
    end

    it "refuses a video over the configured video size, creating nothing" do
      user, project = project_with(role: "editor")
      switch_video_on
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, content_type: "video/mp4", byte_size: StoredFiles.config.video[:size] + 1) }

      expect(response.parsed_body["error"]).to eq(I18n.t("direct_uploads.too_large", max: "500 MB"))
    end

    it "refuses one video more than the writer may have waiting or processing, storing neither blob nor file" do
      user, project = project_with(role: "editor")
      switch_video_on
      videos_waiting_for(user, project)
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, content_type: "video/mp4", byte_size: 1.kilobyte) }

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.videos_waiting", count: StoredFile::VIDEOS_WAITING_LIMIT))
    end

    it "counts videos declared and not sent yet, so one too many is refused before any bytes are" do
      user, project = project_with(role: "editor")
      switch_video_on
      sign_in(user)
      declare = -> { upload(project, content_type: "video/mp4", byte_size: 1.kilobyte) }
      StoredFile::VIDEOS_WAITING_LIMIT.times { declare.call }

      expect_no_blob_or_stored_file_created(&declare)

      expect(StoredFile.all).to all(be_awaiting_upload)
      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.videos_waiting", count: StoredFile::VIDEOS_WAITING_LIMIT))
    end

    it "never answers an insert refused for another reason as the video cap" do
      user, project = project_with(role: "editor")
      switch_video_on
      sign_in(user)
      refused = StoredFile.new.tap { it.errors.add(:kind, :inclusion) }
      allow(StoredFile).to receive(:create!).and_raise(ActiveRecord::RecordInvalid.new(refused))

      allow(Rails.application).to receive(:env_config).and_wrap_original { |original| original.call.merge("action_dispatch.show_exceptions" => :none) }

      expect { upload(project, content_type: "video/mp4", byte_size: 1.kilobyte) }.to raise_error(ActiveRecord::RecordInvalid) { expect(it.record).to be(refused) }
    end

    it "still takes an image from a writer with as many videos waiting as they may have" do
      user, project = project_with(role: "editor")
      switch_video_on
      videos_waiting_for(user, project)
      sign_in(user)

      upload(project, byte_size: 1.kilobyte)

      expect(StoredFile.last).to have_attributes(kind: "image")
    end

    it "states video's types and size to the editor while the app has video on" do
      media_tools_available
      switch_video_on

      limits = Workspaces::Projects::StoredFileUploadsController.editor_limits(create(:workspace))

      expect(limits[:types]).to include("video/mp4", "video/quicktime", "video/webm")
      expect(limits[:video]).to eq(StoredFiles.config.video[:size])
    end

    it "leaves video out of the editor's types, sized 0, while the app has video off" do
      switch_video_off
      media_tools_available

      limits = [ create(:workspace), nil ].map { Workspaces::Projects::StoredFileUploadsController.editor_limits(it) }

      expect(limits.map { it[:types] }).to all(satisfy { |types| !types.intersect?(StoredFile::VIDEO_CONTENT_TYPES) })
      expect(limits.map { it[:video] }).to eq([ 0, 0 ])
    end

    it "leaves video out of the editor's types, sized 0, when nothing can clean it" do
      switch_video_on
      allow(StoredFile::MediaTools).to receive(:available?).and_return(false)

      limits = Workspaces::Projects::StoredFileUploadsController.editor_limits(create(:workspace))

      expect(limits[:types]).not_to include("video/mp4")
      expect(limits[:video]).to eq(0)
    end
  end

  describe "a workspace's own file limits" do
    it "refuses an upload one byte over the workspace's lowered size, creating nothing" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "pdf" => { "size" => 1_000_000 } })
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, content_type: "application/pdf", byte_size: 1_000_001) }

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "accepts an upload at the workspace's lowered size" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "pdf" => { "size" => 1_000_000 } })
      sign_in(user)

      upload(project, content_type: "application/pdf", byte_size: 1_000_000)

      expect(response).to have_http_status(:ok)
    end

    it "words a refusal with the workspace's lowered size" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "image" => { "size" => 500_000 } })
      sign_in(user)

      upload(project, byte_size: 500_001)

      expect(response.parsed_body["error"]).to eq(I18n.t("direct_uploads.too_large", max: "488 KB"))
    end

    it "refuses a declared SVG one byte over the workspace's lowered SVG size" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "svg" => { "size" => 2_000 } })
      sign_in(user)

      upload(project, filename: "a.svg", content_type: "image/svg+xml", byte_size: 2_001)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "accepts a declared SVG at the workspace's lowered SVG size" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "svg" => { "size" => 2_000 } })
      sign_in(user)

      upload(project, filename: "a.svg", content_type: "image/svg+xml", byte_size: 2_000)

      expect(response).to have_http_status(:ok)
    end

    it "turns a file type off: answers 422 with the file_type_turned_off message and writes no blob" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "pdf" => { "enabled" => false } })
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, content_type: "application/pdf", byte_size: 1.kilobyte) }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.file_type_turned_off", file_type: "PDFs"))
    end

    it "turns a declared SVG off with the image file type" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "image" => { "enabled" => false } })
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, filename: "a.svg", content_type: "image/svg+xml", byte_size: 1.kilobyte) }

      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.file_type_turned_off", file_type: "Images"))
    end

    it "names images when a declared PNG is refused with images turned off" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "image" => { "enabled" => false } })
      sign_in(user)

      upload(project, byte_size: 1.kilobyte)

      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.file_type_turned_off", file_type: "Images"))
    end

    it "names PDFs when a declared PDF is refused with images turned off too" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "image" => { "enabled" => false }, "pdf" => { "enabled" => false } })
      sign_in(user)

      upload(project, content_type: "application/pdf", byte_size: 1.kilobyte)

      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.file_type_turned_off", file_type: "PDFs"))
    end

    it "turns SVGs off alone, refusing a declared SVG with the SVG file type's name" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "svg" => { "enabled" => false } })
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, filename: "a.svg", content_type: "image/svg+xml", byte_size: 1.kilobyte) }

      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.file_type_turned_off", file_type: "SVG images"))
    end

    it "still takes a PNG once SVGs alone are off" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "svg" => { "enabled" => false } })
      sign_in(user)

      upload(project, byte_size: 1.kilobyte)

      expect(response).to have_http_status(:ok)
    end

    it "gives the editor the app's own limits when it is asked for none" do
      media_tools_available
      limits = Workspaces::Projects::StoredFileUploadsController.editor_limits

      expect(limits).to eq(types: RichTextUploadsController::CONTENT_TYPES + StoredFile::AUDIO_TYPE_ALIASES.keys,
                           image: StoredFiles.config.image[:size], pdf: StoredFiles.config.pdf[:size],
                           svg: StoredFiles.config.svg[:size], audio: StoredFiles.config.audio[:size], video: StoredFiles.config.video[:size])
    end

    it "still says the type is not allowed for a type the route never takes, whatever is turned off" do
      user, project = project_with(role: "editor")
      project.workspace.update!(file_limits: { "image" => { "enabled" => false } })
      sign_in(user)

      upload(project, filename: "a.txt", content_type: "text/plain", byte_size: 10)

      expect(response.parsed_body["error"]).to eq(I18n.t("direct_uploads.type_not_allowed"))
    end

    it "answers a project viewer with the authorization refusal, never the file_type_turned_off one, when the file type is off" do
      user, project = project_with(role: "viewer")
      project.workspace.update!(file_limits: { "pdf" => { "enabled" => false } })
      sign_in(user)

      upload(project, content_type: "application/pdf", byte_size: 10)

      expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
    end

    it "states the workspace's sizes to the editor" do
      media_tools_available
      project = create(:project)
      project.workspace.update!(file_limits: { "image" => { "size" => 500_000 }, "svg" => { "size" => 2_000 } })

      limits = Workspaces::Projects::StoredFileUploadsController.editor_limits(project.workspace)

      expect(limits).to include(image: 500_000, svg: 2_000, pdf: StoredFiles.config.pdf[:size])
    end

    it "drops a file type that is off from the editor's types, and an SVG with the image file type" do
      media_tools_available
      project = create(:project)
      project.workspace.update!(file_limits: { "pdf" => { "enabled" => false } })
      pdf_off = Workspaces::Projects::StoredFileUploadsController.editor_limits(project.workspace)
      project.workspace.update!(file_limits: { "image" => { "enabled" => false } })
      image_off = Workspaces::Projects::StoredFileUploadsController.editor_limits(project.workspace)

      recordings = StoredFile::AUDIO_CONTENT_TYPES + StoredFile::AUDIO_TYPE_ALIASES.keys + StoredFile::VIDEO_CONTENT_TYPES
      expect(pdf_off[:types]).to match_array(ApplicationRecord::IMAGE_CONTENT_TYPES + %w[image/svg+xml] + recordings)
      expect(pdf_off[:pdf]).to eq(0)
      expect(image_off[:types]).to match_array(%w[application/pdf] + recordings)
    end
  end

  describe "when the workspace has little room left" do
    it "refuses a file that doesn't fit, saying so and creating nothing" do
      user, project = project_with(role: "editor")
      leave_room_for(project.workspace, 10)
      sign_in(user)

      expect_no_blob_or_stored_file_created { upload(project, byte_size: 11) }

      expect(response).to have_http_status(:insufficient_storage)
      expect(response.parsed_body["error"]).to eq(I18n.t("stored_files.storage_full"))
    end

    it "takes a file that just fits" do
      user, project = project_with(role: "editor")
      leave_room_for(project.workspace, 11)
      sign_in(user)

      upload(project, byte_size: 11)

      expect(response).to have_http_status(:ok)
    end

    it "takes a file again once another is released" do
      user, project = project_with(role: "editor")
      kept = create(:stored_file, workspace: project.workspace).seal_upload!(StringIO.new("photo bytes"))
      leave_room_for(project.workspace, 0)
      kept.release!
      sign_in(user)

      upload(project, byte_size: 11)

      expect(response).to have_http_status(:ok)
    end

    it "says a file is too large for its type before saying there is no room" do
      user, project = project_with(role: "editor")
      leave_room_for(project.workspace, 0)
      sign_in(user)

      upload(project, byte_size: StoredFiles.config.image[:size] + 1)

      expect(response.parsed_body["error"]).to include("smaller than")
    end
  end
end
