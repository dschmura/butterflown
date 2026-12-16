require "rails_helper"

RSpec.describe StoredFile do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def without_a_key
    config = ActiveRecord::Encryption.config
    held = config.primary_key
    config.primary_key = nil
    yield
  ensure
    config.primary_key = held
  end

  def temporary_files_made
    made = []
    allow(Tempfile).to receive(:new).and_wrap_original { |original, *args, **options| original.call(*args, **options).tap { made << it } }
    made
  end

  def kept(root) = [ StoredFile.count, ActiveStorage::Blob.count, ActiveStorage::Attachment.count, files_under(root).size ]

  def opened(stored_file) = StoredFile::Original.decrypt(stored_file.upload.download, stored_file_id: stored_file.id)

  def seal_new(bytes, **attributes)
    StoredFile.create_sealed!(StringIO.new(bytes), kind: "image", state: "processing", uploader: create(:user), **attributes)
  end

  def seal_from_disk(uploader:)
    File.open(Rails.root.join("spec/fixtures/files/stored_files/gps.jpg"), "rb") do |io|
      StoredFile.create_sealed!(io, kind: "image", state: "processing", uploader:)
    end
  end

  describe ".create_sealed!" do
    it "stores the upload sealed, under a neutral name and type" do
      bytes = fixture_bytes("gps.jpg")

      stored_file = seal_new(bytes)

      stored = stored_file.reload.upload.download
      expect(stored).not_to eq(bytes)
      expect(stored).not_to include(bytes.byteslice(0, 64))
      expect(stored_file.upload.blob).to have_attributes(content_type: "application/octet-stream", filename: ActiveStorage::Filename.new("original"))
    end

    it "writes one file to storage, and no file there holds the bytes" do
      uploader = create(:user)

      with_own_storage do |root|
        seal_new("plain bytes", uploader:)

        expect(files_under(root).map { File.binread(it) }).to contain_exactly(satisfy { !it.include?("plain bytes") })
      end
    end

    it "seals to the row's own id" do
      stored_file = seal_new("plain bytes")

      expect(opened(stored_file.reload)).to eq("plain bytes")
      expect { StoredFile::Original.decrypt(stored_file.upload.download, stored_file_id: stored_file.id + 1) }.to raise_error(StoredFile::Original::Unreadable)
    end

    it "opens bytes longer than one piece" do
      bytes = Random.bytes(StoredFile::Original::CHUNK_BYTES + 1)
      io = Tempfile.new("upload", binmode: true).tap { it.write(bytes) }

      stored_file = StoredFile.create_sealed!(io, kind: "image", state: "processing", uploader: create(:user))

      expect(opened(stored_file.reload) == bytes).to be(true)
    end

    it "records the newest key's fingerprint" do
      allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ "a" * 32, "b" * 32 ])

      stored_file = seal_new("plain bytes")

      expect(stored_file.reload.original_key_fingerprint).to eq(StoredFile::Original.fingerprints.last)
      expect(StoredFile::Original.fingerprints.uniq.size).to eq(2)
    end

    it "seals an io already read to its end whole" do
      io = StringIO.new("plain bytes").tap(&:read)

      stored_file = StoredFile.create_sealed!(io, kind: "image", state: "processing", uploader: create(:user))

      expect(opened(stored_file.reload)).to eq("plain bytes")
    end

    it "seals a form's uploaded file" do
      tempfile = Tempfile.new("upload", binmode: true).tap { it.write("plain bytes") }
      upload = ActionDispatch::Http::UploadedFile.new(tempfile:, filename: "holiday.jpg", type: "image/jpeg")

      stored_file = StoredFile.create_sealed!(upload, kind: "image", state: "processing", uploader: create(:user))

      expect(opened(stored_file.reload)).to eq("plain bytes")
      expect(stored_file.upload.filename.to_s).to eq("original")
    end

    it "seals an uploaded file whose bytes are in memory" do
      upload = ActionDispatch::Http::UploadedFile.new(tempfile: StringIO.new("plain bytes"), filename: "holiday.jpg", type: "image/jpeg")

      stored_file = StoredFile.create_sealed!(upload, kind: "image", state: "processing", uploader: create(:user))

      expect(opened(stored_file.reload)).to eq("plain bytes")
    end

    it "makes no temporary file for an io that is not on disk, as it does for one that is" do
      uploader = create(:user)
      allow(Dir).to receive(:tmpdir).and_call_original

      StoredFile.create_sealed!(StringIO.new("plain bytes"), kind: "image", state: "processing", uploader:)

      expect(Dir).not_to have_received(:tmpdir)
      seal_from_disk(uploader:)
      expect(Dir).to have_received(:tmpdir)
    end

    it "keeps no row, and raises why, when storage refuses the bytes as the outermost transaction commits" do
      uploader = create(:user)
      refuse_sealed_bytes

      expect { StoredFile.transaction { seal_new("plain bytes", uploader:) } }.to raise_error(Errno::ENOSPC)

      expect(StoredFile.where(uploader:)).to be_empty
    end

    it "writes nothing to storage until the outermost transaction commits" do
      uploader = create(:user)

      with_own_storage do |root|
        before_commit = StoredFile.transaction do
          StoredFile.transaction(requires_new: true) { seal_new("plain bytes", uploader:) }
          files_under(root).size
        end

        expect(before_commit).to eq(0)
        expect(opened(StoredFile.last)).to eq("plain bytes")
      end
    end

    it "keeps no row, blob or stored file when an outer transaction rolls back" do
      uploader = create(:user)

      with_own_storage do |root|
        expect do
          StoredFile.transaction do
            seal_new("plain bytes", uploader:)
            raise ActiveRecord::Rollback
          end
        end.not_to change { kept(root) }
      end
    end

    it "raises and keeps nothing without a key, even when the caller's transaction carries on" do
      uploader = create(:user)

      with_own_storage do |root|
        expect do
          StoredFile.transaction do
            expect { without_a_key { seal_new("plain bytes", uploader:) } }.to raise_error(ActiveRecord::Encryption::Errors::Configuration)
          end
        end.not_to change { kept(root) }
      end
    end

    it "keeps the sealed temporary file until the outer commit, then closes it, with no name on disk" do
      uploader = create(:user)
      made = temporary_files_made

      open_before_commit = StoredFile.transaction do
        seal_from_disk(uploader:)
        GC.start
        made.map(&:closed?)
      end

      expect(open_before_commit).to eq([ false ])
      expect(made.sole).to be_closed
      expect(made.sole.path).to be_nil
      expect(opened(StoredFile.last)).to eq(fixture_bytes("gps.jpg"))
    end

    it "closes the sealed temporary file after a rollback" do
      uploader = create(:user)
      made = temporary_files_made

      StoredFile.transaction do
        seal_from_disk(uploader:)
        raise ActiveRecord::Rollback
      end

      expect(made.sole).to be_closed
      expect(made.sole.path).to be_nil
    end

    { "the file is reloaded" => ->(stored_file) { stored_file.reload },
      "the file is locked" => ->(stored_file) { stored_file.with_lock { stored_file.update!(position: 2) } },
      "its row is updated through another instance" => ->(stored_file) { StoredFile.find(stored_file.id).update!(position: 2) },
      "its row is touched through another instance" => ->(stored_file) { StoredFile.find(stored_file.id).touch } }.each do |change, apply|
      it "stores the bytes when #{change} before the outer commit" do
        stored_file = StoredFile.transaction { seal_new("plain bytes").tap(&apply) }

        expect(opened(StoredFile.find(stored_file.id))).to eq("plain bytes")
      end
    end

    it "has the bytes in storage by the time a job queued in the same transaction is enqueued" do
      adapter = StoredFile::ProcessJob.queue_adapter
      stored_at_enqueue = []
      allow(adapter).to receive(:enqueue).and_wrap_original do |original, job|
        if job.is_a?(StoredFile::ProcessJob)
          blob = job.arguments.first.upload.blob
          stored_at_enqueue << blob.service.exist?(blob.key)
        end
        original.call(job)
      end

      StoredFile.transaction { seal_new("plain bytes").tap { StoredFile::ProcessJob.perform_later(it, it.revision) } }

      expect(stored_at_enqueue).to eq([ true ])
    end

    it "raises when storage refuses the bytes after the commit, closing the temporary file and queueing no job" do
      uploader = create(:user)
      made = temporary_files_made
      allow(ActiveStorage::Blob.service).to receive(:upload).and_raise(Errno::ENOSPC)

      expect do
        StoredFile.transaction { seal_from_disk(uploader:).tap { StoredFile::ProcessJob.perform_later(it, it.revision) } }
      end.to raise_error(Errno::ENOSPC)

      expect(made.sole).to be_closed
      expect(StoredFile::ProcessJob).not_to have_been_enqueued
    end

    it "refuses a recording past its uploader's waiting cap, keeping nothing" do
      uploader = create(:user)
      StoredFile::VIDEOS_WAITING_LIMIT.times { seal_new("video bytes", kind: "video", uploader:) }

      with_own_storage do |root|
        expect do
          expect { seal_new("video bytes", kind: "video", uploader:) }.to raise_error(ActiveRecord::RecordInvalid) { expect(it.record).to be_waiting_refused }
        end.not_to change { kept(root) }
      end
    end

    it "counts the uploader's files on other holders when it is called through a holder" do
      uploader = create(:user)
      StoredFile::VIDEOS_WAITING_LIMIT.times { seal_new("video bytes", kind: "video", uploader:) }
      holder = TestHolder.create!

      expect { holder.stored_files.create_sealed!(StringIO.new("video bytes"), kind: "video", slot: "recording", state: "processing", uploader:) }
        .to raise_error(ActiveRecord::RecordInvalid) { expect(it.record).to be_waiting_refused }
      expect(holder.stored_files).to be_empty
    end
  end

  describe "#seal_upload!" do
    it "answers the stored file, its upload sealed" do
      stored_file = create(:stored_file)

      answered = stored_file.seal_upload!(StringIO.new("plain bytes"))

      expect(answered).to be(stored_file)
      expect(opened(stored_file.reload)).to eq("plain bytes")
    end

    it "replaces an upload the file already has, and purges the earlier one" do
      stored_file = seal_new("first bytes", state: "failed")
      earlier = stored_file.upload.blob

      perform_enqueued_jobs { stored_file.seal_upload!(StringIO.new("second bytes")) }

      expect(opened(stored_file.reload)).to eq("second bytes")
      expect(ActiveStorage::Blob.exists?(earlier.id)).to be(false)
      expect(earlier.service.exist?(earlier.key)).to be(false)
    end

    it "keeps the earlier upload and its fingerprint when the replacement rolls back" do
      stored_file = seal_new("first bytes")
      fingerprint = stored_file.original_key_fingerprint
      allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_wrap_original { |held| [ *Array(held.call), "b" * 32 ] }

      perform_enqueued_jobs do
        StoredFile.transaction do
          stored_file.seal_upload!(StringIO.new("second bytes"))
          raise ActiveRecord::Rollback
        end
      end

      expect(opened(stored_file.reload)).to eq("first bytes")
      expect(stored_file.original_key_fingerprint).to eq(fingerprint)
    end

    it "stores only the last bytes when a file is sealed twice in one transaction" do
      uploader = create(:user)

      with_own_storage do |root|
        perform_enqueued_jobs do
          StoredFile.transaction { seal_new("first bytes", uploader:).seal_upload!(StringIO.new("second bytes")) }
        end

        expect(opened(StoredFile.last)).to eq("second bytes")
        expect(ActiveStorage::Blob.count).to eq(1)
        expect(files_under(root).size).to eq(1)
      end
    end

    it "keeps the first bytes when a second seal in its own savepoint rolls back" do
      uploader = create(:user)

      perform_enqueued_jobs do
        StoredFile.transaction do
          stored_file = seal_new("first bytes", uploader:)
          StoredFile.transaction(requires_new: true) do
            stored_file.seal_upload!(StringIO.new("second bytes"))
            raise ActiveRecord::Rollback
          end
        end
      end

      expect(opened(StoredFile.last)).to eq("first bytes")
      expect(ActiveStorage::Blob.count).to eq(1)
    end

    it "refuses a file that already has an original, even one this instance has not seen, keeping it and its fingerprint" do
      stored_file = processing_upload.first
      expect(stored_file.original).not_to be_attached
      StoredFile.find(stored_file.id).process(stored_file.revision)
      held = StoredFile.find(stored_file.id).slice(:original_key_fingerprint, :updated_at)

      with_own_storage do |root|
        expect do
          expect { stored_file.seal_upload!(StringIO.new("second bytes")) }.to raise_error(StoredFile::Sealing::HasOriginal)
        end.not_to change { kept(root) }
      end

      expect(stored_file.reload.slice(:original_key_fingerprint, :updated_at)).to eq(held)
      expect(stored_file.opened_original.read).to eq(fixture_bytes("gps.jpg"))
    end

    it "closes the sealed temporary file when it refuses, though the caller's transaction commits" do
      stored_file = ready_stored_file
      made = temporary_files_made

      File.open(Rails.root.join("spec/fixtures/files/stored_files/gps.jpg"), "rb") do |io|
        StoredFile.transaction { expect { stored_file.seal_upload!(io) }.to raise_error(StoredFile::Sealing::HasOriginal) }
      end

      expect(made.sole).to be_closed
    end

    it "records the fingerprint on an instance read before a refusal cleared it" do
      stored_file = seal_new("first bytes")
      stored_file.fail_stuck!(stored_file.revision)

      stored_file.seal_upload!(StringIO.new("second bytes"))

      expect(stored_file.reload).to be_upload_sealed
    end

    it "refuses a file not saved yet, which has no id to bind the seal to" do
      stored_file = build(:stored_file)

      expect { stored_file.seal_upload!(StringIO.new("plain bytes")) }.to raise_error(ArgumentError, /not saved/)
      expect(stored_file).to be_new_record
    end
  end

  describe "Active Storage's analyzers" do
    # As a fork's own analyzer might: the stock ones never take sealed bytes.
    def analyze_every_blob
      allow(ActiveStorage).to receive(:analyzers).and_return([ Class.new(ActiveStorage::Analyzer) { define_singleton_method(:accept?) { |_blob| true } } ])
    end

    it "are never sent a sealed upload" do
      analyze_every_blob

      stored_file = seal_new("plain bytes")

      expect(ActiveStorage::AnalyzeJob).not_to have_been_enqueued.with(stored_file.upload.blob)
    end
  end

  describe "#receive_upload!" do
    # Runs the block once the bytes are sealed and before they are attached, as another request would land.
    def once_sealed
      allow(StoredFile::Original).to receive(:encrypt_file).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap { yield }
      end
    end

    def sent_file(bytes) = Tempfile.new("sent", binmode: true).tap { it.write(bytes) }

    it "seals the upload of a waiting file, which goes on waiting" do
      stored_file = create(:stored_file)

      answered = stored_file.receive_upload!(sent_file("plain bytes"))

      expect(answered).to be(stored_file)
      expect(stored_file.reload).to be_upload_sealed
      expect(stored_file.state).to eq("waiting")
      expect(opened(stored_file)).to eq("plain bytes")
    end

    it "seals before it opens a transaction" do
      stored_file = create(:stored_file)
      sent = sent_file("plain bytes")
      open_while_sealing = nil
      once_sealed { open_while_sealing = StoredFile.connection.open_transactions }
      open_before = StoredFile.connection.open_transactions

      stored_file.receive_upload!(sent)

      expect(open_while_sealing).to eq(open_before)
    end

    it "reads the sealed file's checksum and names its key before it opens a transaction" do
      stored_file = create(:stored_file)
      open_before = StoredFile.connection.open_transactions
      open_at = Hash.new { |seen, work| seen[work] = [] }
      allow(ActiveStorage::Blob).to receive(:build_after_unfurling).and_wrap_original do |original, **options|
        original.call(**options).tap { open_at[:checksum] << StoredFile.connection.open_transactions }
      end
      allow(StoredFile::Original).to receive(:fingerprint).and_wrap_original do |original, *args|
        original.call(*args).tap { open_at[:key] << StoredFile.connection.open_transactions }
      end

      stored_file.receive_upload!(sent_file("plain bytes"))

      expect(open_at).to eq(checksum: [ open_before ], key: [ open_before ])
    end

    it "refuses a second upload, keeping the first and storing nothing more" do
      stored_file = create(:stored_file)

      with_own_storage do |root|
        stored_file.receive_upload!(sent_file("first bytes"))

        expect do
          expect { stored_file.receive_upload!(sent_file("second bytes")) }.to raise_error(StoredFile::Sealing::NotAwaitingUpload)
        end.not_to change { kept(root) }
        expect(opened(stored_file.reload)).to eq("first bytes")
      end
    end

    it "keeps the upload that landed while this one was being sealed, and closes its own sealed file" do
      stored_file = create(:stored_file)
      sent = sent_file("later bytes")
      landed = false
      made = temporary_files_made
      once_sealed do
        next if landed

        landed = true
        StoredFile.find(stored_file.id).receive_upload!(StringIO.new("earlier bytes"))
      end

      expect { stored_file.receive_upload!(sent) }.to raise_error(StoredFile::Sealing::NotAwaitingUpload)

      expect(opened(stored_file.reload)).to eq("earlier bytes")
      expect(made.sole).to be_closed
    end

    it "refuses a file claimed while its upload was being sealed, leaving the claim as it was" do
      stored_file = create(:stored_file)
      holder = create(:document)
      sent = sent_file("plain bytes")
      once_sealed { StoredFile.find(stored_file.id).claim!(holder:) }

      expect { stored_file.receive_upload!(sent) }.to raise_error(StoredFile::Sealing::NotAwaitingUpload)

      expect(stored_file.reload).to have_attributes(state: "processing", holder:, original_key_fingerprint: nil)
      expect(stored_file.upload).not_to be_attached
    end

    it "takes the upload off again when storage refuses its bytes, so the next send is taken whole" do
      stored_file = create(:stored_file)
      made = temporary_files_made

      with_own_storage do |root|
        refuse_sealed_bytes
        perform_enqueued_jobs { expect { stored_file.receive_upload!(sent_file("first bytes")) }.to raise_error(Errno::ENOSPC) }

        refused = StoredFile.find(stored_file.id)
        expect(refused).to have_attributes(state: "waiting", original_key_fingerprint: nil)
        expect(refused).to be_awaiting_upload
        expect([ ActiveStorage::Blob.count, ActiveStorage::Attachment.count, files_under(root).size ]).to eq([ 0, 0, 0 ])
        expect(made.select { it.path.nil? }).to all(be_closed)

        accept_sealed_bytes
        refused.receive_upload!(sent_file("second bytes"))
        expect(opened(refused.reload)).to eq("second bytes")
      end
    end

    it "still raises why storage refused the bytes when the upload can't be taken off" do
      stored_file = create(:stored_file)
      refuse_sealed_bytes
      allow(StoredFile).to receive(:find).and_raise(ActiveRecord::StatementTimeout)
      allow(Rails.error).to receive(:report)

      expect { stored_file.receive_upload!(sent_file("plain bytes")) }.to raise_error(Errno::ENOSPC)

      expect(Rails.error).to have_received(:report).with(an_instance_of(ActiveRecord::StatementTimeout), hash_including(handled: true))
    end
  end

  describe "#opened_upload" do
    it "opens the sealed upload" do
      stored_file = seal_new("plain bytes").reload

      expect(stored_file.opened_upload.read).to eq("plain bytes")
    end

    it "is unreadable with no upload, for a raw one, and once its stored bytes change" do
      raw = hold_raw_upload_from_before(create(:stored_file))
      changed = seal_new("plain bytes").reload
      File.binwrite(changed.upload.blob.service.path_for(changed.upload.blob.key), "x" * 64)

      [ create(:stored_file), raw, changed ].each do |stored_file|
        expect { stored_file.opened_upload }.to raise_error(StoredFile::Original::Unreadable)
      end
    end
  end

  describe "#attachable_content_type" do
    { "image" => "image/*", "pdf" => "application/pdf", "audio" => "audio/*", "video" => "video/*" }.each do |kind, type|
      it "is #{type} for a sealed #{kind}, as for one with no upload" do
        expect(seal_new("plain bytes", kind:).reload.attachable_content_type).to eq(type)
      end
    end
  end

  describe "#attachable_content_type for raw bytes declared as the type sealed bytes have" do
    it "answers by kind" do
      raw = hold_raw_upload_from_before(create(:stored_file), "plain bytes", declared: "application/octet-stream")

      expect(raw.attachable_content_type).to eq("image/*")
    end
  end

  describe "#upload_sealed?" do
    it "is true once the upload is sealed" do
      expect(seal_new("plain bytes").reload).to be_upload_sealed
    end

    it "is false with no upload, and for a raw one" do
      raw = hold_raw_upload_from_before(create(:stored_file), "plain bytes", declared: "image/jpeg")

      expect(create(:stored_file)).not_to be_upload_sealed
      expect(raw).not_to be_upload_sealed
    end

    it "is false for a raw upload that replaces a sealed one, though the fingerprint stays" do
      stored_file = seal_new("plain bytes")

      hold_raw_upload_from_before(stored_file, "raw bytes")

      expect(stored_file.original_key_fingerprint).to be_present
      expect(stored_file).not_to be_upload_sealed
    end

    it "is false for raw bytes declared as the type sealed bytes have" do
      raw = hold_raw_upload_from_before(create(:stored_file), "plain bytes", declared: "application/octet-stream")

      expect(raw.upload.content_type).to eq("application/octet-stream")
      expect(raw).not_to be_upload_sealed
    end
  end
end
