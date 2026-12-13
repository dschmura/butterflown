require "rails_helper"

# Proven on TestHolder (spec/support/test_holders.rb): a recording slot taking audio or video, a picture slot taking images.
RSpec.describe HoldsFiles do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def silent_wav = "RIFF#{[ 36 ].pack("V")}WAVEfmt #{[ 16, 1, 1, 8000, 8000, 1, 8 ].pack("VvvVVvv")}data#{[ 0 ].pack("V")}".b

  def ready_picture(holder)
    picture = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))
    picture.process(picture.revision)
    picture.reload
  end

  describe ".holds_file" do
    it "names the kinds a slot takes" do
      expect(TestHolder.recording_kinds).to eq(%i[audio video])
    end

    it "adds nothing to a holder that declares no slot" do
      expect(create(:user)).not_to respond_to(:recording_file)
      expect(create(:user).holds_one_file_in?("picture")).to be(false)
    end
  end

  describe "#replace_<slot>!" do
    it "refuses a file whose bytes are not a kind the slot takes, storing nothing" do
      holder = TestHolder.create!

      expect { holder.replace_recording!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user)) }
        .to raise_error(HoldsFiles::WrongKind)
      expect(holder.stored_files).to be_empty
    end

    it "holds a recording in the slot, processing, by its uploader, in the holder's workspace" do
      workspace = create(:workspace)
      holder = TestHolder.create!(workspace:)
      uploader = create(:user)

      recording = holder.replace_recording!(upload: StringIO.new(silent_wav), uploader:)

      expect(recording.reload).to have_attributes(holder:, slot: "recording", kind: "audio", state: "processing", uploader:, workspace:)
      expect(recording.upload).to be_attached
      expect(StoredFile::ProcessJob).to have_been_enqueued.with(recording, recording.revision)
    end
  end

  describe "#<slot>_file" do
    it "is the newest ready file in the slot while a newer one processes" do
      holder = TestHolder.create!
      ready = ready_picture(holder)

      holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))

      expect(holder.picture_file).to eq(ready)
    end

    it "is the newest file when none in the slot is ready, and nil for an empty slot" do
      holder = TestHolder.create!

      newest = holder.replace_recording!(upload: StringIO.new(silent_wav), uploader: create(:user))

      expect(holder.recording_file).to eq(newest)
      expect(holder.picture_file).to be_nil
    end

    it "is the later of two files still processing" do
      holder = TestHolder.create!
      holder.replace_recording!(upload: StringIO.new(silent_wav), uploader: create(:user))

      later = holder.replace_recording!(upload: StringIO.new(silent_wav), uploader: create(:user))

      expect(holder.recording_file).to eq(later)
    end

    it "is never a child of the slot's file" do
      holder = TestHolder.create!
      recording = holder.replace_recording!(upload: StringIO.new(silent_wav), uploader: create(:user))

      create(:stored_file, parent: recording, slot: "recording")

      expect(holder.recording_file).to eq(recording)
    end
  end

  describe "replacing" do
    it "releases the slot's earlier file, and its children, once the new one is ready" do
      holder = TestHolder.create!
      earlier = ready_picture(holder)
      child = create(:stored_file, parent: earlier)

      newer = ready_picture(holder)

      expect(StoredFile.where(id: [ earlier.id, child.id ])).to be_empty
      expect(holder.picture_file).to eq(newer)
    end

    it "keeps the earlier file when the new one fails" do
      holder = TestHolder.create!
      earlier = ready_picture(holder)
      failing = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))

      failing.fail_too_large!(failing.revision)

      expect(holder.picture_file).to eq(earlier)
      expect(failing.reload.state).to eq("failed")
    end

    it "lets the later of two replacements win, whichever is ready first" do
      holder = TestHolder.create!
      first = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))
      second = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))

      second.process(second.revision)
      first.process(first.revision)

      expect(holder.stored_files.reload).to eq([ second ])
    end

    it "keeps the later replacement while the earlier one is ready first" do
      holder = TestHolder.create!
      first = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))
      second = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))

      first.process(first.revision)

      expect(holder.stored_files.reload).to contain_exactly(first, second)
    end

    it "releases nothing for a file in a slot the holder holds no one file in" do
      holder = TestHolder.create!
      earlier = ready_stored_file(holder:, slot: "loose")

      ready_stored_file(holder:, slot: "loose")

      expect(StoredFile.exists?(earlier.id)).to be(true)
    end

    it "keeps a child named for the slot, which goes only with its own parent" do
      holder = TestHolder.create!
      recording = holder.replace_recording!(upload: StringIO.new(silent_wav), uploader: create(:user))
      cover = create(:stored_file, parent: recording, slot: "picture")

      ready_picture(holder)

      expect(StoredFile.exists?(cover.id)).to be(true)
    end

    it "releases nothing in another holder's slot" do
      neighbour = TestHolder.create!
      kept = ready_picture(neighbour)

      ready_picture(TestHolder.create!)

      expect(StoredFile.exists?(kept.id)).to be(true)
    end
  end

  describe "releasing a holder" do
    it "destroys its slotted files and their children together" do
      holder = TestHolder.create!
      recording = holder.replace_recording!(upload: StringIO.new(silent_wav), uploader: create(:user))
      child = create(:stored_file, parent: recording)

      holder.destroy!

      expect(StoredFile.where(id: [ recording.id, child.id ])).to be_empty
    end
  end
end
