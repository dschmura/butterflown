require "rails_helper"

# Proven on TestHolder (spec/support/test_holders.rb): a recording slot taking audio or video, a picture slot taking images.
RSpec.describe HoldsFiles do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def silent_wav = "RIFF#{[ 36 ].pack("V")}WAVEfmt #{[ 16, 1, 1, 8000, 8000, 1, 8 ].pack("VvvVVvv")}data#{[ 0 ].pack("V")}".b

  def mp4_header = [ 24 ].pack("N") + "ftypmp42" + [ 0 ].pack("N") + "mp42isom"

  def ready_picture(holder)
    picture = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))
    picture.process(picture.revision)
    picture.reload
  end

  describe ".holds_file" do
    it "names the kinds a slot takes" do
      expect(TestHolder.recording_kinds).to eq(%i[audio video])
    end

    it "answers a slot named either way" do
      expect(TestHolder.create!.holds_one_file_in?(:picture)).to be(true)
    end

    it "refuses a slot declared twice" do
      holder_class = Class.new(ApplicationRecord) do
        self.table_name = "test_holders"
        include HoldsFiles
        holds_file :picture, kinds: %i[image]
      end

      expect { holder_class.holds_file(:picture, kinds: %i[image]) }.to raise_error(ArgumentError)
    end

    it "leaves the test-only holder out of a schema dump once its table is dropped after the run" do
      dumped = StringIO.new
      TestHolderTable.drop

      ActiveRecord::SchemaDumper.dump(ActiveRecord::Base.connection_pool, dumped)

      expect(dumped.string).to include('create_table "stored_files"')
      expect(dumped.string).not_to include("test_holders")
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

    it "stores the upload sealed, and no file in storage holds its bytes" do
      holder = TestHolder.create!
      uploader = create(:user)

      with_own_storage do |root|
        picture = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader:)

        expect(picture.reload).to be_upload_sealed
        expect(picture.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
        expect(files_under(root).size).to eq(1)
        expect(files_holding(fixture_bytes("gps.jpg"), root)).to be_empty
      end
    end

    it "raises for a holder not saved yet, saving neither it nor a file" do
      holder = TestHolder.new
      uploader = create(:user)

      expect { holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader:) }.to raise_error(ActiveRecord::ActiveRecordError)

      expect(holder).to be_new_record
      expect([ TestHolder.count, StoredFile.count, ActiveStorage::Blob.count ]).to eq([ 0, 0, 0 ])
    end

    it "shows the new file among files the holder had already loaded" do
      holder = TestHolder.create!
      holder.stored_files.load

      picture = holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user))

      expect(holder.stored_files.to_a).to eq([ picture ])
    end

    it "keeps no new file or blob, and the slot's earlier file, when the caller's transaction rolls back" do
      holder = TestHolder.create!
      earlier = ready_picture(holder)
      uploader = create(:user)

      with_own_storage do |root|
        perform_enqueued_jobs do
          expect do
            StoredFile.transaction do
              holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader:)
              raise ActiveRecord::Rollback
            end
          end.not_to change { [ StoredFile.ids.sort, ActiveStorage::Blob.ids.sort ] }
        end

        expect(files_under(root)).to be_empty
      end
      expect(holder.picture_file).to eq(earlier)
    end

    it "keeps the earlier file shown and no new row or blob, and raises why, when storage refuses the bytes" do
      holder = TestHolder.create!
      earlier = ready_picture(holder)
      uploader = create(:user)
      clear_enqueued_jobs
      refuse_sealed_bytes

      perform_enqueued_jobs(except: StoredFile::ProcessJob) do
        expect do
          expect { holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader:) }.to raise_error(Errno::ENOSPC)
        end.not_to change { [ StoredFile.ids.sort, ActiveStorage::Blob.ids.sort ] }
      end

      expect(holder.reload.picture_file).to eq(earlier)
      expect(StoredFile::ProcessJob).not_to have_been_enqueued
    end

    it "uses none of the uploader's places for waiting videos when storage refuses the bytes" do
      holder = TestHolder.create!
      uploader = create(:user)
      refuse_sealed_bytes

      StoredFile::VIDEOS_WAITING_LIMIT.times do
        expect { holder.replace_recording!(upload: StringIO.new(mp4_header), uploader:) }.to raise_error(Errno::ENOSPC)
      end

      expect(StoredFile.waiting_full?(uploader, "video")).to be(false)
    end

    it "keeps what the caller's transaction wrote, the earlier file and no new row when storage refuses the bytes as it commits" do
      holder = TestHolder.create!
      earlier = ready_picture(holder)
      uploader = create(:user)
      workspace = create(:workspace)
      refuse_sealed_bytes

      expect do
        StoredFile.transaction do
          holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader:)
          holder.update!(workspace:)
        end
      end.to raise_error(Errno::ENOSPC)

      expect(holder.reload).to have_attributes(workspace:, picture_file: earlier, stored_files: [ earlier ])
    end

    it "keeps no new row when its job can't be queued" do
      holder = TestHolder.create!
      uploader = create(:user)
      allow(StoredFile::ProcessJob).to receive(:perform_later).and_raise(ActiveJob::EnqueueError)

      expect { holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader:) }.to raise_error(ActiveJob::EnqueueError)

      expect(StoredFile.where(holder:)).to be_empty
    end

    it "never analyzes the upload here, leaving its bytes to the job" do
      holder = TestHolder.create!
      analyzed = []
      count_analysis = ->(*, payload) { analyzed << payload[:analyzer] }

      held = ActiveSupport::Notifications.subscribed(count_analysis, "analyze.active_storage") do
        [ holder.replace_picture!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: create(:user)),
          holder.replace_recording!(upload: StringIO.new(silent_wav), uploader: create(:user)) ]
      end

      expect(analyzed).to be_empty
      held.each { |stored_file| expect(stored_file.upload.blob.metadata.keys).not_to include("width", "height", "duration", "bit_rate", "sample_rate") }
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

    it "releases nothing when a child named for the slot is ready" do
      holder = TestHolder.create!
      picture = ready_picture(holder)
      recording = holder.replace_recording!(upload: StringIO.new(silent_wav), uploader: create(:user))

      ready_stored_file(parent: recording, slot: "picture")

      expect(StoredFile.exists?(picture.id)).to be(true)
    end

    it "releases nothing in the holder a slotted file is copied to" do
      workspace = create(:workspace)
      holder = TestHolder.create!(workspace:)
      kept = ready_picture(holder)
      copy = ready_picture(TestHolder.create!(workspace:)).copy_for(holder:, workspace:, by: create(:user))

      copy.process(copy.revision)

      expect(copy.reload).to have_attributes(state: "ready", slot: nil)
      expect(holder.picture_file).to eq(kept)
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
