require "rails_helper"

RSpec.describe Workspace do
  def limit_storage(bytes) = allow(StoredFiles.config).to receive(:workspace_storage).and_return(bytes)

  def blob(bytes) = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x" * bytes), filename: "stored", content_type: "application/octet-stream", identify: false)

  # Attached past the model's validations: only the blobs' sizes are read here.
  def stored_file_of(workspace, holding, **attributes)
    create(:stored_file, workspace:, **attributes).tap do |stored_file|
      holding.each { |name, bytes| ActiveStorage::Attachment.insert!({ record_type: "StoredFile", record_id: stored_file.id, name:, blob_id: blob(bytes).id, created_at: Time.current }) }
    end
  end

  describe "#storage_used" do
    it "is zero for a workspace with no files" do
      workspace = create(:workspace)

      expect(workspace.storage_used).to eq(0)
    end

    it "adds up everything kept for each of its files" do
      workspace = create(:workspace)
      stored_file_of(workspace, { upload: 1 })
      stored_file_of(workspace, { original: 10, file: 100, animation: 1000 })

      expect(workspace.storage_used).to eq(1111)
    end

    it "counts a video's poster and captions" do
      workspace = create(:workspace)
      video = stored_file_of(workspace, { file: 1 }, kind: "video")
      stored_file_of(workspace, { file: 10 }, kind: "image", parent: video, slot: "poster")
      stored_file_of(workspace, { file: 100 }, kind: "caption", parent: video)

      expect(workspace.storage_used).to eq(111)
    end

    it "leaves out other workspaces' files, and files in none" do
      workspace = create(:workspace)
      stored_file_of(create(:workspace), { file: 10 })
      stored_file_of(nil, { file: 100 })

      expect(workspace.storage_used).to eq(0)
    end

    it "gives a file's bytes back once it is released" do
      workspace = create(:workspace)
      stored_file = stored_file_of(workspace, { file: 10 })

      stored_file.release!

      expect(workspace.storage_used).to eq(0)
    end
  end

  describe "#storage_room_for?" do
    it "has room up to the limit, and not a byte past it" do
      workspace = create(:workspace)
      stored_file_of(workspace, { file: 60 })
      limit_storage(100)

      expect([ workspace.storage_room_for?(40), workspace.storage_room_for?(41) ]).to eq([ true, false ])
    end

    it "keeps room for each copy still to be made, until its bytes are stored" do
      workspace = create(:workspace)
      source = stored_file_of(workspace, { original: 10, file: 100 })
      copies = Array.new(2) { create(:stored_file, workspace:, copied_from: source, state: "processing") }
      limit_storage(140)

      expect([ workspace.storage_room_for?(10), workspace.storage_room_for?(11) ]).to eq([ true, false ])

      copies.each { it.update_columns(state: "failed") }
      expect(workspace.storage_room_for?(30)).to be(true)
    end

    it "counts a copy once when its own original is stored" do
      workspace = create(:workspace)
      source = stored_file_of(workspace, { original: 10 })
      stored_file_of(workspace, { original: 10 }, copied_from: source, state: "processing")
      limit_storage(30)

      expect(workspace.storage_room_for?(10)).to be(true)
    end

    it "has no room for a byte when it is already over" do
      workspace = create(:workspace)
      stored_file_of(workspace, { file: 60 })
      limit_storage(50)

      expect(workspace.storage_room_for?(1)).to be(false)
    end

    it "has no room when the whole app is full, though the workspace isn't" do
      workspace = create(:workspace)
      stored_file_of(create(:workspace), { file: 60 })
      allow(StoredFiles.config).to receive(:app_storage).and_return(60)

      expect(workspace.storage_room_for?(1)).to be(false)
    end

    it "has room for anything when no limit is set" do
      workspace = create(:workspace)
      limit_storage(nil)

      expect(workspace.storage_room_for?(1.petabyte)).to be(true)
    end
  end

  describe "#check_storage_room!" do
    it "raises only when the bytes don't fit" do
      workspace = create(:workspace)
      limit_storage(10)

      expect { workspace.check_storage_room!(10) }.not_to raise_error
      expect { workspace.check_storage_room!(11) }.to raise_error(Workspace::Storage::Full)
    end
  end
end
