require "rails_helper"

RSpec.describe RichTextUploadsController, type: :controller do
  def upload
    post :create, params: { blob: { filename: "photo.png", byte_size: 1.kilobyte, checksum: OpenSSL::Digest::MD5.base64digest("photo bytes"),
                                     content_type: "image/png" } }
  end

  def expect_nothing_written
    counts = -> { [ ActiveStorage::Blob.count, StoredFile.count ] }
    expect { yield }.not_to change(&counts)
  end

  describe "a route that never authorizes" do
    controller(described_class) do
      allow_unauthenticated_access

      private

      def upload_workspace = Workspace.first
    end

    it "refuses the upload before it makes a blob" do
      expect_nothing_written do
        expect { upload }.to raise_error(Pundit::AuthorizationNotPerformedError)
      end
    end
  end

  describe "a route that names no workspace" do
    controller(described_class) do
      allow_unauthenticated_access

      def create
        skip_authorization
        super
      end
    end

    it "fails loudly, naming the missing method, before it makes a blob" do
      expect_nothing_written do
        expect { upload }.to raise_error(NotImplementedError, /upload_workspace/)
      end
    end
  end

  describe "a route whose workspace is nil" do
    controller(described_class) do
      allow_unauthenticated_access

      def create
        skip_authorization
        super
      end

      private

      def upload_workspace = nil
    end

    it "fails loudly before it makes a blob" do
      expect_nothing_written do
        expect { upload }.to raise_error(RuntimeError, /upload_workspace answered no workspace/)
      end
    end
  end

  describe "a route that authorizes and names its workspace" do
    controller(described_class) do
      def create
        authorize Resource.new(project: Project.sole), :create?
        super
      end

      private

      def upload_workspace = Project.sole.workspace
    end

    it "makes a waiting stored file in that workspace, held by the uploader" do
      project = create(:project)
      user = create(:user)
      add_member(project.workspace, user: user)
      create(:project_membership, project: project, user: user, role: "editor")
      session_record = user.sessions.create!(user_agent: "RSpec", ip_address: "127.0.0.1",
                                             last_active_at: Time.current, reauthenticated_at: Time.current)
      cookies.signed[Authenticatable.session_cookie] = session_record.id

      upload

      expect(StoredFile.sole).to have_attributes(state: "waiting", workspace: project.workspace, uploader: user)
      expect(response.parsed_body["attachable_sgid"]).to eq(StoredFile.sole.attachable_sgid)
    end
  end
end
