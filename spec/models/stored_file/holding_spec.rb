require "rails_helper"

RSpec.describe StoredFile do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def waiting_upload
    create(:stored_file).seal_upload!(StringIO.new(fixture_bytes("gps.jpg")))
  end

  describe "holding" do
    describe "#claim!" do
      it "makes a waiting, unheld file the holder's and processing" do
        stored_file = waiting_upload
        holder = create(:user)

        stored_file.claim!(holder:)

        expect(stored_file.reload).to have_attributes(holder:, state: "processing")
      end

      it "enqueues the job with the revision it claimed at" do
        stored_file = waiting_upload
        stored_file.update!(revision: 3)

        stored_file.claim!(holder: create(:user))

        expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, 3)
      end

      it "enqueues nothing, and changes nothing, when the surrounding transaction rolls back" do
        stored_file = waiting_upload

        StoredFile.transaction do
          stored_file.claim!(holder: create(:user))
          raise ActiveRecord::Rollback
        end

        expect(StoredFile::ProcessJob).not_to have_been_enqueued
        expect(stored_file.reload).to have_attributes(holder: nil, state: "waiting")
      end

      it "refuses a file another record already holds" do
        stored_file = waiting_upload
        first = create(:user)
        stored_file.update_columns(holder_type: "User", holder_id: first.id)

        expect { stored_file.claim!(holder: create(:user)) }.to raise_error(StoredFile::Holding::NotClaimable)
        expect(stored_file.reload.holder).to eq(first)
      end

      it "refuses a file that is not waiting" do
        stored_file = waiting_upload
        stored_file.update_column(:state, "failed")

        expect { stored_file.claim!(holder: create(:user)) }.to raise_error(StoredFile::Holding::NotClaimable)
        expect(stored_file.reload).to have_attributes(holder: nil, state: "failed")
      end
    end

    describe "#release!" do
      it "destroys the row" do
        stored_file = ready_stored_file

        stored_file.release!

        expect(StoredFile).not_to exist(stored_file.id)
      end

      it "purges its blobs, by the jobs Active Storage enqueues" do
        stored_file = ready_stored_file
        blobs = [ stored_file.file.blob, stored_file.original.blob ]

        stored_file.release!
        perform_enqueued_jobs(only: ActiveStorage::PurgeJob)

        expect(ActiveStorage::Blob.where(id: blobs.map(&:id))).to be_empty
      end
    end

    describe "#copy_for" do
      def copyable(workspace)
        ready_stored_file(workspace:, details: { "filename" => "figure.jpg" }, shown_details: [ "filename" ], edits: { "crop" => { "x" => 0, "y" => 0, "w" => 4, "h" => 4 } }, description: "A figure")
      end

      it "refuses to copy a video for no one, creating nothing, so no copy can pass the video cap uncounted" do
        workspace = create(:workspace)
        source = copyable(workspace).tap { it.update!(kind: "video") }

        expect { source.copy_for(holder: create(:user), workspace:, by: nil) }.to raise_error(ArgumentError).and(change(StoredFile, :count).by(0))
      end

      it "refuses to copy a recording for no one, as a video, so no copy passes the recording cap uncounted" do
        workspace = create(:workspace)
        source = copyable(workspace).tap { it.update!(kind: "audio") }

        expect { source.copy_for(holder: create(:user), workspace:, by: nil) }.to raise_error(ArgumentError).and(change(StoredFile, :count).by(0))
      end

      it "still copies an image for no one" do
        workspace = create(:workspace)

        expect(copyable(workspace).copy_for(holder: create(:user), workspace:, by: nil)).to be_persisted
      end

      it "refuses to copy a file of any kind without naming the writer" do
        workspace = create(:workspace)
        source = copyable(workspace)

        expect { source.copy_for(holder: create(:user), workspace:) }.to raise_error(ArgumentError, /missing keyword: :by/).and(change(StoredFile, :count).by(0))
      end

      it "copies a video for the writer it names, counting it against them" do
        workspace = create(:workspace)
        source = copyable(workspace).tap { it.update!(kind: "video") }
        writer = create(:user)

        copy = source.copy_for(holder: create(:user), workspace:, by: writer)

        expect(copy).to have_attributes(kind: "video", copied_by: writer)
      end

      it "makes a new processing file for the holder, with what the source says about itself" do
        workspace = create(:workspace)
        source = copyable(workspace)
        holder = create(:user)

        copy = source.copy_for(holder:, workspace:, by: create(:user))

        expect(copy).to have_attributes(
          uploader: source.uploader, holder:, workspace:, kind: source.kind, state: "processing",
          details: source.details, edits: source.edits, description: "A figure", original_content_type: "image/jpeg"
        )
        expect(copy.id).not_to eq(source.id)
      end

      it "leaves a queued frame out of the copy, so its first frame pick is taken at once" do
        workspace = create(:workspace)
        source = copyable(workspace).tap { it.update!(kind: "video", edits: it.edits.merge("poster_at" => 3, "frame_queued_at" => Time.current.iso8601)) }

        copy = source.copy_for(holder: create(:user), workspace:, by: create(:user))

        expect(copy.edits).to eq(source.edits.except("frame_queued_at"))
        expect(copy.edits).to include("poster_at" => 3, "crop" => source.edits["crop"])
      end

      it "starts the copy with nothing shown, keeping the description and details" do
        workspace = create(:workspace)
        source = copyable(workspace)

        copy = source.copy_for(holder: create(:user), workspace:, by: create(:user))

        expect(copy).to have_attributes(shown_details: [], description: "A figure", details: source.details)
      end

      it "names its source and reads nothing, leaving the bytes to the job" do
        workspace = create(:workspace)
        source = copyable(workspace)
        downloads = []
        count_download = ->(*, payload) { downloads << payload[:key] }

        copy = ActiveSupport::Notifications.subscribed(count_download, /\Aservice_(streaming_)?download\.active_storage\z/) do
          source.copy_for(holder: create(:user), workspace:, by: create(:user))
        end

        expect(copy.reload.copied_from).to eq(source)
        expect(copy.upload).not_to be_attached
        expect(downloads).to be_empty
      end

      it "enqueues the job for the copy" do
        workspace = create(:workspace)
        source = copyable(workspace)

        copy = source.copy_for(holder: create(:user), workspace:, by: create(:user))

        expect(StoredFile::ProcessJob).to have_been_enqueued.with(copy, copy.revision)
      end

      it "leaves the source as it was" do
        workspace = create(:workspace)
        source = copyable(workspace)
        before = source.attributes

        source.copy_for(holder: create(:user), workspace:, by: create(:user))

        expect(source.reload.attributes).to eq(before)
        expect(StoredFile::Original.decrypt(source.original.download, stored_file_id: source.id)).to eq(fixture_bytes("gps.jpg"))
      end

      it "is ready once the job has run, with the original sealed again under the copy's id" do
        workspace = create(:workspace)
        source = copyable(workspace)

        copy = source.copy_for(holder: create(:user), workspace:, by: create(:user))
        perform_enqueued_jobs(only: StoredFile::ProcessJob)
        copy.reload

        expect(copy.state).to eq("ready")
        expect(StoredFile::Original.decrypt(copy.original.download, stored_file_id: copy.id)).to eq(fixture_bytes("gps.jpg"))
      end

      it "seals the copy's original so that it does not open with the source's id" do
        workspace = create(:workspace)
        source = copyable(workspace)

        copy = source.copy_for(holder: create(:user), workspace:, by: create(:user))
        perform_enqueued_jobs(only: StoredFile::ProcessJob)

        expect { StoredFile::Original.decrypt(copy.reload.original.download, stored_file_id: source.id) }.to raise_error(StoredFile::Original::Unreadable)
      end

      it "refuses a file that is not ready, creating nothing" do
        workspace = create(:workspace)
        source = copyable(workspace)
        source.update_column(:state, "processing")

        expect { source.copy_for(holder: create(:user), workspace:, by: create(:user)) }.to raise_error(StoredFile::Holding::NotCopyable).and(change(StoredFile, :count).by(0))
      end

      it "refuses a file with no original, creating nothing" do
        workspace = create(:workspace)
        source = copyable(workspace)
        source.original.purge

        expect { source.reload.copy_for(holder: create(:user), workspace:, by: create(:user)) }.to raise_error(StoredFile::Holding::NotCopyable).and(change(StoredFile, :count).by(0))
      end

      it "refuses a file whose original was removed, creating nothing" do
        workspace = create(:workspace)
        source = copyable(workspace)
        source.remove_original!

        expect { source.copy_for(holder: create(:user), workspace:, by: create(:user)) }.to raise_error(StoredFile::Holding::OriginalRemoved).and(change(StoredFile, :count).by(0))
      end

      it "refuses another workspace, creating nothing" do
        source = copyable(create(:workspace))

        expect { source.copy_for(holder: create(:user), workspace: create(:workspace), by: create(:user)) }.to raise_error(StoredFile::Holding::NotCopyable).and(change(StoredFile, :count).by(0))
      end
    end

    describe "#sweep_unclaimed" do
      it "destroys a waiting file nobody holds" do
        stored_file = waiting_upload

        swept = stored_file.sweep_unclaimed

        expect([ swept, described_class.exists?(stored_file.id) ]).to eq([ true, false ])
      end

      it "keeps a file that was claimed after this copy of it was read" do
        stored_file = waiting_upload
        described_class.find(stored_file.id).claim!(holder: create(:user))

        swept = stored_file.sweep_unclaimed

        expect([ swept, described_class.exists?(stored_file.id) ]).to eq([ false, true ])
      end
    end
  end
end
