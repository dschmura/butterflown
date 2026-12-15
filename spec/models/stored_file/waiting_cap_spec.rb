require "rails_helper"

# One writer's waiting or processing files hold a shared queue; see /docs/developer/stored-files.
RSpec.describe StoredFile do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def queued(kind, count, **attributes) = Array.new(count) { create(:stored_file, kind:, state: "processing", **attributes) }

  def audio_upload(uploader:)
    build(:stored_file, kind: "audio", uploader:).tap do |stored_file|
      stored_file.upload.attach(io: StringIO.new("recording bytes"), filename: "upload", content_type: "audio/mpeg")
    end
  end

  def ready_audio_with_original(uploader:, workspace:)
    create(:stored_file, kind: "audio", uploader:, workspace:, state: "ready", original_content_type: "audio/mpeg").tap do |stored_file|
      stored_file.original.attach(io: StringIO.new(StoredFile::Original.encrypt("recording bytes", stored_file_id: stored_file.id)), **StoredFile::Original::STORED_AS)
    end
  end

  describe "the waiting cap of audio" do
    it "is ten, where video stays at two" do
      expect(StoredFile::WAITING_LIMITS).to eq("audio" => 10, "video" => 2)
    end

    it "takes a tenth recording and refuses the eleventh, naming the kind and the count" do
      uploader = create(:user)
      queued("audio", 9, uploader:)
      expect(audio_upload(uploader:)).to be_valid
      queued("audio", 1, uploader:)

      refused = audio_upload(uploader:)

      expect(refused).not_to be_valid
      expect(refused.errors[:base]).to eq([ "You already have 10 recordings being prepared. Add another once one of them is ready." ])
      expect(refused).to be_waiting_refused
    end

    it "counts audio and video apart" do
      uploader = create(:user)
      queued("video", StoredFile::VIDEOS_WAITING_LIMIT, uploader:)

      expect(StoredFile.waiting_full?(uploader, "audio")).to be(false)
      expect(StoredFile.waiting_full?(uploader, "video")).to be(true)
    end

    it "counts a copy against the writer who made it" do
      writer = create(:user)
      source = create(:stored_file, kind: "audio", state: "ready")
      queued("audio", 10, uploader: source.uploader, copied_from: source, copied_by: writer)

      copy = build(:stored_file, kind: "audio", state: "processing", uploader: source.uploader, copied_from: source, copied_by: writer)

      expect(copy).not_to be_valid
      expect(copy.errors[:base].sole).to include("10 recordings")
    end

    it "refuses a reprocess while the user it counts against has ten waiting, moving nothing" do
      allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
      workspace = create(:workspace)
      stored_file = ready_audio_with_original(uploader: create(:user), workspace:)
      queued("audio", 10, uploader: stored_file.uploader)

      expect { stored_file.reprocess!(by: stored_file.uploader, edits: { "audio_track" => 1 }) }
        .to raise_error(ActiveRecord::RecordInvalid) { expect(it.record.errors[:base].sole).to include("10 recordings") }

      expect(stored_file.reload.state).to eq("ready")
    end

    it "refuses a rich-text save that would paste an eleventh, as an error on the body" do
      project = create(:project)
      document = create(:resource, project:).resourceable
      source = ready_audio_with_original(uploader: create(:user), workspace: project.workspace)
      source.update!(holder: create(:resource, project:).resourceable)
      queued("audio", 10, uploader: project.created_by)

      document.write(%(<action-text-attachment sgid="#{source.attachable_sgid}" content-type="audio/mpeg"></action-text-attachment>), by: project.created_by, workspace: project.workspace)

      expect(document.errors.details[:body]).to eq([ { error: :audios_waiting, count: 10 } ])
      expect(document.stored_files).to be_empty
    end
  end

  describe "how long an unclaimed upload counts" do
    it "counts a waiting row for its first hour only, for each kind" do
      uploader = create(:user)
      StoredFile::WAITING_LIMITS.each do |kind, limit|
        queued(kind, limit, uploader:, state: "waiting")
        expect(StoredFile.waiting_full?(uploader, kind)).to be(true)

        travel_to(61.minutes.from_now) { expect(StoredFile.waiting_full?(uploader, kind)).to be(false) }
        StoredFile.where(uploader:).delete_all
      end
    end

    it "counts a processing row however long it has been there" do
      uploader = create(:user)
      queued("video", StoredFile::VIDEOS_WAITING_LIMIT, uploader:)

      travel_to(3.days.from_now) { expect(StoredFile.waiting_full?(uploader, "video")).to be(true) }
    end
  end
end
