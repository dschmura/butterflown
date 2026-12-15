require "rails_helper"

RSpec.describe "Stored file previews", type: :request do
  include StoredFileFixtures

  def uploaded_stored_file(bytes: fixture_bytes("gps.jpg"), declared: "image/jpeg", state: "waiting", uploader: create(:user))
    stored_file = create(:stored_file, uploader:, state:)
    stored_file.upload.attach(io: StringIO.new(bytes), filename: "holiday-at-home.jpg", content_type: declared)
    stored_file
  end

  def sealed_stored_file(uploader:, bytes: fixture_bytes("gps.jpg"), state: "waiting")
    StoredFile.create_sealed!(StringIO.new(bytes), kind: "image", state:, uploader:)
  end

  def preview_path_for(stored_file) = stored_file_preview_path(stored_file.signed_id(purpose: :stored_file))

  describe "GET /files/:id/preview" do
    it "serves the upload's bytes to its uploader while the file waits" do
      uploader = create(:user)
      stored_file = uploaded_stored_file(uploader:)
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("image/jpeg")
      expect(response.body.b).to eq(fixture_bytes("gps.jpg"))
    end

    it "serves a sealed upload's plain bytes and type to its uploader" do
      uploader = create(:user)
      stored_file = sealed_stored_file(uploader:)
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("image/jpeg")
      expect(response.body.b).to eq(fixture_bytes("gps.jpg"))
    end

    it "is not found for another signed-in user when the upload is sealed" do
      stored_file = sealed_stored_file(uploader: create(:user))
      sign_in(create(:user))

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found when the sealed bytes are not an image" do
      uploader = create(:user)
      stored_file = sealed_stored_file(uploader:, bytes: "%PDF-1.4 not an image at all")
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "serves the upload while the file is processing" do
      uploader = create(:user)
      stored_file = uploaded_stored_file(uploader:, state: "processing")
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:ok)
    end

    it "keeps the preview out of every cache, sandboxes it and names it neutrally" do
      uploader = create(:user)
      stored_file = uploaded_stored_file(uploader:)
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response.headers["Cache-Control"]).to include("private", "no-store")
      expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
      expect(response.headers["Content-Security-Policy"]).to start_with("sandbox;").and include("default-src 'none'")
      expect(response.headers["Content-Disposition"]).to eq(%(inline; filename="file.jpg"; filename*=UTF-8''file.jpg))
    end

    it "serves the type the bytes are, not the type the client declared" do
      uploader = create(:user)
      stored_file = uploaded_stored_file(uploader:, declared: "image/png")
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response.media_type).to eq("image/jpeg")
    end

    it "is not found when the bytes are not an image, whatever the client declared" do
      uploader = create(:user)
      stored_file = uploaded_stored_file(uploader:, bytes: "%PDF-1.4 not an image at all", declared: "image/jpeg")
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found when the bytes are an SVG" do
      uploader = create(:user)
      svg = %(<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"><rect width="1" height="1"/></svg>)
      stored_file = uploaded_stored_file(uploader:, bytes: svg, declared: "image/png")
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "sends the uploader of a ready file to its served address" do
      uploader = create(:user)
      stored_file = ready_stored_file(uploader:)
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response).to redirect_to(served_path(stored_file))
    end

    it "is not found for another member of the uploader's workspace" do
      workspace = create(:workspace)
      uploader = add_member(workspace).user
      stored_file = uploaded_stored_file(uploader:)
      sign_in(add_member(workspace).user)

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found for another signed-in user" do
      stored_file = uploaded_stored_file
      sign_in(create(:user))

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found, not redirected, for someone else on a ready file" do
      stored_file = ready_stored_file
      sign_in(create(:user))

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found for a failed file" do
      uploader = create(:user)
      stored_file = uploaded_stored_file(uploader:, state: "failed")
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found when the upload is gone" do
      uploader = create(:user)
      stored_file = uploaded_stored_file(uploader:)
      stored_file.upload.purge
      sign_in(uploader)

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found when the upload is purged while it is being read" do
      uploader = create(:user)
      stored_file = uploaded_stored_file(uploader:)
      sign_in(uploader)
      allow_any_instance_of(ActiveStorage::Blob).to receive(:download).and_raise(ActiveStorage::FileNotFoundError)

      get preview_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "is not found for a blob's signed id" do
      uploader = create(:user)
      stored_file = uploaded_stored_file(uploader:)
      sign_in(uploader)

      get stored_file_preview_path(stored_file.upload.blob.signed_id)

      expect(response).to have_http_status(:not_found)
    end

    it "sends someone signed out to sign in" do
      stored_file = uploaded_stored_file

      get preview_path_for(stored_file)

      expect(response).to redirect_to(new_session_path)
    end
  end

  describe "GET /files/:id/original" do
    %w[waiting processing].each do |state|
      it "is not found for the uploader of a sealed upload still #{state}" do
        uploader = create(:user)
        stored_file = sealed_stored_file(uploader:, state:)
        sign_in(uploader)

        get stored_file_original_path(stored_file.signed_id(purpose: :stored_file))

        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
