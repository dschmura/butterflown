require "rails_helper"

# A copy is queued by the writer who pasted it, so it counts against them; see /docs/developer/stored-files.
RSpec.describe StoredFile do
  describe "#copied_by" do
    def video_copy(copied_by:, uploader: create(:user), state: "processing")
      source = create(:stored_file, kind: "video", uploader:, state: "ready")
      create(:stored_file, kind: "video", uploader:, state:, copied_from: source, copied_by:)
    end

    it "names the writer who made the copy, and nobody once that writer is deleted, keeping the copy" do
      writer = create(:user)
      copy = video_copy(copied_by: writer)

      writer.destroy!

      expect(copy.reload.copied_by_id).to be_nil
    end

    it "counts a writer's waiting video copies against that writer" do
      writer = create(:user)
      StoredFile::VIDEOS_WAITING_LIMIT.times { video_copy(copied_by: writer) }

      expect(StoredFile.waiting_full?(writer, "video")).to be(true)
    end

    it "counts a writer's own upload and their copy together" do
      writer = create(:user)
      create(:stored_file, kind: "video", uploader: writer, state: "waiting")
      (StoredFile::VIDEOS_WAITING_LIMIT - 1).times { video_copy(copied_by: writer) }

      expect(StoredFile.waiting_full?(writer, "video")).to be(true)
    end

    it "never counts a copy against the source's uploader, so others pasting their video cannot block their uploads" do
      uploader = create(:user)
      StoredFile::VIDEOS_WAITING_LIMIT.times { video_copy(copied_by: create(:user), uploader:) }

      expect(StoredFile.waiting_full?(uploader, "video")).to be(false)
    end

    it "counts no copy that is ready or failed" do
      writer = create(:user)
      StoredFile::VIDEOS_WAITING_LIMIT.times { |n| video_copy(copied_by: writer, state: n.even? ? "ready" : "failed") }

      expect(StoredFile.waiting_full?(writer, "video")).to be(false)
    end

    it "refuses a writer's next video copy at its insert once they have the limit waiting, storing nothing" do
      writer = create(:user)
      StoredFile::VIDEOS_WAITING_LIMIT.times { video_copy(copied_by: writer) }

      expect { video_copy(copied_by: writer) }.to raise_error(ActiveRecord::RecordInvalid) { expect(it.record.errors).to be_of_kind(:base, :videos_waiting) }
      expect(StoredFile.where(copied_by: writer).count).to eq(StoredFile::VIDEOS_WAITING_LIMIT)
    end

    it "makes a copy of an image whatever the writer has waiting" do
      writer = create(:user)
      StoredFile::VIDEOS_WAITING_LIMIT.times { video_copy(copied_by: writer) }
      source = create(:stored_file, state: "ready")

      copy = create(:stored_file, uploader: source.uploader, state: "processing", copied_from: source, copied_by: writer)

      expect(copy).to be_persisted
    end
  end
end
