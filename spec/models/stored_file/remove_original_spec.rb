require "rails_helper"

RSpec.describe StoredFile do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def storage_files(*blobs) = blobs.select { it.service.exist?(it.key) }

  def refuse_cleaning
    allow(StoredFile::Cleaning).to receive(:clean_image).and_raise(StoredFile::Cleaning::Refused.new(:not_cleaned))
  end

  # The removal lands after the job has read the bytes and before it finishes.
  def while_cleaning(&removal)
    allow(StoredFile::Cleaning).to receive(:clean_image).and_wrap_original do |clean, *arguments, **options|
      clean.call(*arguments, **options).tap { removal.call }
    end
  end

  def remove_elsewhere(stored_file) = StoredFile.find(stored_file.id).remove_original!

  def removed = have_attributes(original_removed_at: be_present, original_content_type: nil, original_key_fingerprint: nil)

  def without_the_sealing_key(&)
    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return("b" * 32)
    yield
  ensure
    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_call_original
  end

  def holding_no_sealed_bytes = satisfy("hold no upload and no original") { !it.upload.attached? && !it.original.attached? }

  describe "#remove_original!" do
    it "removes a ready file's original, and keeps the cleaned file, its sizes and its details" do
      stored_file = ready_stored_file
      original = stored_file.original.blob
      kept = [ stored_file.file.blob, *stored_file.file.blob.variant_records.map { it.image.blob } ]
      before = stored_file.attributes.except("original_removed_at", "original_content_type", "original_key_fingerprint")

      answer = perform_enqueued_jobs { stored_file.remove_original! }

      expect(answer).to eq(stored_file)
      expect(stored_file.reload).to removed.and holding_no_sealed_bytes
      expect(stored_file.original_removed?).to be(true)
      expect(storage_files(original, *kept)).to eq(kept)
      expect(stored_file.attributes).to include(before)
    end

    it "keeps the original when the surrounding transaction rolls back" do
      stored_file = ready_stored_file

      perform_enqueued_jobs do
        StoredFile.transaction do
          stored_file.remove_original!
          raise ActiveRecord::Rollback
        end
      end

      kept = StoredFile.find(stored_file.id)
      expect(kept).to have_attributes(original_removed?: false, original_content_type: "image/jpeg", original_key_fingerprint: be_present)
      expect(kept.opened_original.read).to eq(fixture_bytes("gps.jpg"))
    end

    it "asks for the purge only once the surrounding transaction commits, on defaults that enqueue at once" do
      allow(ActiveStorage::PurgeJob).to receive(:enqueue_after_transaction_commit).and_return(false)
      stored_file = ready_stored_file

      StoredFile.transaction do
        stored_file.remove_original!
        expect(ActiveStorage::PurgeJob).not_to have_been_enqueued
      end

      expect(ActiveStorage::PurgeJob).to have_been_enqueued.once
    end

    it "leaves the bytes of a run that died before the purge to the sweep of unattached blobs" do
      stored_file = ready_stored_file
      original = stored_file.original.blob
      stored_file.remove_original!
      clear_enqueued_jobs

      travel(UnattachedBlobsSweepJob::GRACE_PERIOD + 1.minute) { perform_enqueued_jobs { UnattachedBlobsSweepJob.perform_later } }

      expect(storage_files(original)).to be_empty
    end

    it "changes nothing the second time" do
      stored_file = ready_stored_file
      stored_file.remove_original!
      first = stored_file.reload.attributes
      clear_enqueued_jobs

      travel(1.hour) { stored_file.remove_original! }

      expect(stored_file.reload.attributes).to eq(first)
      expect(ActiveStorage::PurgeJob).not_to have_been_enqueued
    end

    it "gives the original to nobody, even while a file being prepared still holds its bytes" do
      ready = ready_stored_file
      processing, = processing_upload

      [ ready, processing ].each(&:remove_original!)

      expect([ ready, processing ].map { it.original_for?(it.uploader) }).to eq([ false, false ])
    end

    it "refuses to clean the file again, or to pick a track, the one it plays included" do
      stored_file = ready_stored_file
      stored_file.remove_original!

      expect { stored_file.reprocess!(by: stored_file.uploader) }.to raise_error(StoredFile::Processing::NotReprocessable)
      expect { stored_file.pick_track!("audio", nil, by: stored_file.uploader) }.to raise_error(StoredFile::Processing::NotReprocessable)
      expect(stored_file.reload.state).to eq("ready")
    end

    it "lets a waiting file become ready, then keeps neither its upload nor an original" do
      stored_file = create(:stored_file).seal_upload!(StringIO.new(fixture_bytes("gps.jpg")))
      upload = stored_file.upload.blob

      stored_file.remove_original!
      expect(stored_file.reload.upload).to be_attached
      perform_enqueued_jobs { stored_file.process(stored_file.begin_processing!) }

      expect(stored_file.reload).to removed.and holding_no_sealed_bytes
      expect(stored_file).to have_attributes(state: "ready", width: be_present)
      expect(storage_files(upload)).to be_empty
    end

    it "takes the bytes sent after a removal, and keeps them only until they are cleaned" do
      stored_file = create(:stored_file)
      stored_file.remove_original!

      stored_file.receive_upload!(StringIO.new(fixture_bytes("gps.jpg")))
      perform_enqueued_jobs { stored_file.process(stored_file.begin_processing!) }

      expect(stored_file.reload).to removed.and holding_no_sealed_bytes
      expect(stored_file.state).to eq("ready")
    end

    it "keeps nothing of an upload being cleaned when the removal lands" do
      stored_file, revision = processing_upload
      upload = stored_file.upload.blob
      while_cleaning { remove_elsewhere(stored_file) }

      perform_enqueued_jobs { stored_file.process(revision) }

      expect(stored_file.reload).to removed.and holding_no_sealed_bytes
      expect(stored_file.state).to eq("ready")
      expect(storage_files(upload)).to be_empty
    end

    it "keeps nothing of a raw upload from the version before, the seal its cleaning made included" do
      stored_file = hold_raw_upload_from_before(create(:stored_file, state: "processing"))
      while_cleaning { remove_elsewhere(stored_file) }

      perform_enqueued_jobs { stored_file.process(stored_file.revision) }

      expect(stored_file.reload).to removed.and holding_no_sealed_bytes
      expect(stored_file.state).to eq("ready")
      expect(ActiveStorage::Blob.unattached).to be_empty
    end

    it "keeps no original after a second cleaning, under the same key or a newer one" do
      same_key, newer_key = Array.new(2) { ready_stored_file }
      originals = [ same_key, newer_key ].map { it.original.blob }
      [ same_key, newer_key ].each { it.reprocess!(by: it.uploader) }

      [ same_key, newer_key ].each(&:remove_original!)
      expect([ same_key, newer_key ].map { it.reload.original.attached? }).to eq([ true, true ])
      perform_enqueued_jobs { same_key.process(same_key.revision) }
      allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_wrap_original { |held| [ *Array(held.call), "b" * 32 ] }
      perform_enqueued_jobs { newer_key.process(newer_key.revision) }

      expect([ same_key, newer_key ].map(&:reload)).to all(removed.and(holding_no_sealed_bytes).and(have_attributes(state: "ready")))
      expect(storage_files(*originals)).to be_empty
      expect(ActiveStorage::Blob.unattached).to be_empty
    end

    it "keeps no original after a second cleaning that is refused, and goes back to its earlier cleaned file" do
      stored_file = ready_stored_file
      original = stored_file.original.blob
      cleaned = stored_file.file.blob
      stored_file.reprocess!(by: stored_file.uploader)
      stored_file.remove_original!
      refuse_cleaning

      perform_enqueued_jobs { stored_file.process(stored_file.revision) }

      expect(stored_file.reload).to removed.and holding_no_sealed_bytes
      expect(stored_file).to have_attributes(state: "ready", failure: nil)
      expect(stored_file.file.blob).to eq(cleaned)
      expect(storage_files(original, cleaned)).to eq([ cleaned ])
    end

    def failed_second_cleaning(**attributes)
      stored_file = ready_stored_file(**attributes)
      refuse_cleaning
      stored_file.reprocess!(by: stored_file.uploader)
      stored_file.process(stored_file.revision)
      expect(stored_file.reload).to have_attributes(state: "failed", failure: "not_cleaned")
      allow(StoredFile::Cleaning).to receive(:clean_image).and_call_original
      stored_file
    end

    def refreshes_of(holder) = have_broadcasted_to(holder.to_gid_param)

    it "puts a file whose second cleaning was refused back to its earlier cleaned file, with its bytes or without" do
      holding, emptied = Array.new(2) { failed_second_cleaning }
      emptied.original.purge

      [ holding, emptied ].each(&:remove_original!)

      expect([ holding, emptied ].map(&:reload)).to all(removed.and(holding_no_sealed_bytes).and(have_attributes(state: "ready", failure: nil)))
      expect([ holding, emptied ].map(&:file)).to all(be_attached)
    end

    it "leaves a file that was never cleaned failed, with its reason" do
      stored_file, revision = processing_upload
      without_the_sealing_key { stored_file.process(revision) }

      stored_file.remove_original!

      expect(stored_file.reload).to removed.and have_attributes(state: "failed", failure: "source_unreadable")
    end

    it "refreshes the holder's readers once the surrounding transaction commits, when the file goes back to ready" do
      holder = create(:user)
      stored_file = failed_second_cleaning(holder:)

      expect do
        StoredFile.transaction do
          expect { stored_file.remove_original! }.not_to refreshes_of(holder)
        end
      end.to refreshes_of(holder).once
    end

    it "refreshes the holder's readers when a poster goes back to ready, its video unchanged" do
      holder = create(:user)
      parent = create(:stored_file, kind: "video", state: "ready", holder:)
      poster = failed_second_cleaning(parent:, slot: "poster", uploader: parent.uploader, holder:)

      expect { parent.remove_original! }.to refreshes_of(holder).once
      expect(poster.reload.state).to eq("ready")
    end

    it "refreshes nobody when no state changes, or when the surrounding transaction rolls back" do
      holder = create(:user)
      ready = ready_stored_file(holder:)
      failed = failed_second_cleaning(holder:)

      expect do
        ready.remove_original!
        StoredFile.transaction do
          failed.remove_original!
          raise ActiveRecord::Rollback
        end
      end.not_to refreshes_of(holder)
    end

    it "takes bytes that arrived after the first removal, keeping that removal's date" do
      ready = ready_stored_file
      failed = create(:stored_file, state: "failed", failure: "not_cleaned")
      kept_by_an_older_version = ready_stored_file
      stored_files = [ ready, failed, kept_by_an_older_version ]
      stored_files.each(&:remove_original!)
      removed_at = stored_files.map { it.reload.original_removed_at }
      [ ready, failed ].each { it.seal_upload!(StringIO.new("plain bytes")) }
      sealed = StringIO.new(StoredFile::Original.encrypt("plain bytes", stored_file_id: kept_by_an_older_version.id))
      kept_by_an_older_version.original.attach(io: sealed, **StoredFile::Original::STORED_AS)
      arrived = [ ready.upload.blob, failed.upload.blob, kept_by_an_older_version.original.blob ]

      travel(1.hour) { perform_enqueued_jobs { stored_files.each(&:remove_original!) } }

      expect(stored_files.map(&:reload)).to all(removed.and(holding_no_sealed_bytes))
      expect(stored_files.map(&:original_removed_at)).to eq(removed_at)
      expect(stored_files.map(&:state)).to eq(%w[ready failed ready])
      expect(storage_files(*arrived)).to be_empty
    end

    it "keeps nothing of an upload refused because its key is missing" do
      stored_file, revision = processing_upload
      upload = stored_file.upload.blob
      stored_file.remove_original!

      perform_enqueued_jobs { without_the_sealing_key { stored_file.process(revision) } }

      expect(stored_file.reload).to removed.and holding_no_sealed_bytes
      expect(stored_file).to have_attributes(state: "failed", failure: "source_unreadable")
      expect(storage_files(upload)).to be_empty
    end

    it "takes the upload a refusal kept for its missing key, so the key check stops counting it" do
      stored_file, revision = processing_upload
      upload = stored_file.upload.blob

      without_the_sealing_key do
        stored_file.process(revision)
        expect(StoredFile::Original.unreadable_count).to eq(1)
        perform_enqueued_jobs { remove_elsewhere(stored_file) }
        expect(StoredFile::Original.unreadable_count).to eq(0)
      end

      expect(stored_file.reload).to removed.and holding_no_sealed_bytes
      expect(storage_files(upload)).to be_empty
    end

    it "takes a raw upload left on a finished file by the version before" do
      stored_files = %w[failed ready].map { hold_raw_upload_from_before(create(:stored_file, state: it)) }
      uploads = stored_files.map { it.upload.blob }

      perform_enqueued_jobs { stored_files.each(&:remove_original!) }

      expect(stored_files.map(&:reload)).to all(holding_no_sealed_bytes)
      expect(storage_files(*uploads)).to be_empty
    end

    it "removes the originals of its poster and its cover too, finished or still being prepared" do
      parent = create(:stored_file, kind: "video", state: "ready")
      poster = ready_stored_file(parent:, slot: "poster")
      cover, revision = processing_upload(parent:, slot: "cover")

      parent.remove_original!
      perform_enqueued_jobs { cover.process(revision) }

      expect([ poster, cover ].map(&:reload)).to all(removed.and(holding_no_sealed_bytes).and(have_attributes(state: "ready")))
    end

    it "lets a poster or a cover made from the file afterwards keep no original either" do
      parent = create(:stored_file, kind: "video", state: "ready")
      read_before = StoredFile.find(parent.id)
      parent.remove_original!

      perform_enqueued_jobs do
        read_before.attach_poster(StringIO.new(fixture_bytes("gps.jpg")))
        read_before.attach_cover(StringIO.new(fixture_bytes("gps.jpg")))
      end

      made = parent.children.reload
      expect(made.map(&:slot)).to contain_exactly("poster", "cover")
      expect(made).to all(removed.and(holding_no_sealed_bytes).and(have_attributes(state: "ready")))
    end

    it "lets a poster uploaded afterwards keep its own original until the next removal" do
      parent = create(:stored_file, kind: "video", state: "ready")
      parent.remove_original!

      perform_enqueued_jobs { parent.replace_poster!(upload: StringIO.new(fixture_bytes("gps.jpg")), uploader: parent.uploader) }
      expect(parent.poster.original).to be_attached
      parent.remove_original!

      expect(parent.poster).to removed.and holding_no_sealed_bytes
    end

    def source_and_copy
      source = ready_stored_file(workspace: create(:workspace))
      [ source, source.copy_for(holder: create(:user), workspace: source.workspace, by: create(:user)) ]
    end

    def refused_for_the_removal = have_attributes(state: "failed", failure: "original_removed").and(holding_no_sealed_bytes).and(satisfy("hold no file") { !it.file.attached? })

    it "fails a copy not yet made from the file" do
      source, copy = source_and_copy
      perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { source.remove_original! }

      copy.process(copy.revision)

      expect(copy.reload).to refused_for_the_removal
    end

    it "fails a copy that has read the original but isn't finished, and leaves none of its blobs" do
      source, copy = source_and_copy
      while_cleaning { remove_elsewhere(source) }

      perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { copy.process(copy.revision) }

      expect(copy.reload).to refused_for_the_removal
      expect(ActiveStorage::Blob.unattached).to be_empty
    end

    it "fails a copy that finds the original purged as it opens it, its blob already read or not" do
      made = Array.new(2) { source_and_copy }
      made.each_with_index do |(source, copy), index|
        copy.copied_from.reload
        allow(copy.copied_from).to receive(:opened_original).and_wrap_original do |open|
          copy.copied_from.original.blob if index.zero?
          perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { remove_elsewhere(source) }
          open.call
        end
      end

      made.each { |_source, copy| copy.process(copy.revision) }

      expect(made.map { |_source, copy| copy.reload }).to all(refused_for_the_removal)
    end

    it "fails a copy of a file being cleaned again, which still holds its original" do
      source, copy = source_and_copy
      source.reprocess!(by: source.uploader)
      source.remove_original!

      copy.process(copy.revision)

      expect(source.reload.original).to be_attached
      expect(copy.reload).to refused_for_the_removal
    end

    it "leaves a finished copy its own original, to be cleaned again from" do
      source, copy = source_and_copy
      copy.process(copy.revision)

      perform_enqueued_jobs(only: ActiveStorage::PurgeJob) { source.remove_original! }
      copy.reload.reprocess!(by: copy.owner)
      copy.process(copy.revision)

      expect(copy.reload.state).to eq("ready")
      expect(copy.opened_original.read).to eq(fixture_bytes("gps.jpg"))
    end
  end
end
