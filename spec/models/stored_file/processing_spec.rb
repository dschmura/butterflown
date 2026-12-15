require "rails_helper"

RSpec.describe StoredFile do
  include StoredFileFixtures
  include ActiveJob::TestHelper

  def sealed_upload(bytes = fixture_bytes("gps.jpg"), **attributes)
    StoredFile.create_sealed!(StringIO.new(bytes), kind: "image", state: "processing", uploader: create(:user), **attributes).reload
  end

  def hold_a_newer_key
    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_wrap_original { |held| [ *Array(held.call), "b" * 32 ] }
  end

  # On disk alone, so the blob still has the checksum of the bytes it was given.
  def change_in_storage(blob) = File.binwrite(blob.service.path_for(blob.key), "x" * blob.byte_size)

  def bar_svg(padding: 0) = %(<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><title>A red bar</title><desc>Sales  rose</desc><!--#{" " * padding}--><rect width="40" height="20" fill="red"/></svg>)

  # gps.jpg is stored 1600x1200 with an EXIF rotation, so the cleaner draws it upright.
  def gps_drawn_size = Vips::Image.new_from_buffer(fixture_bytes("gps.jpg"), "").autorot.then { |image| [ image.width, image.height ] }

  def held_by_user_with_limits(limits)
    holder = create(:user)
    allow(holder).to receive(:stored_file_limits).and_return(limits)
    create(:stored_file, uploader: holder, holder: holder)
  end

  describe "#limit_for" do
    it "is the kind's ceiling for a file in no workspace" do
      stored_file = create(:stored_file)

      expect(stored_file.limit_for(:size)).to eq(StoredFiles.config.image[:size])
    end

    it "is the ceiling of a PDF's own kind" do
      stored_file = create(:stored_file, kind: "pdf")

      expect(stored_file.limit_for(:size)).to eq(StoredFiles.config.pdf[:size])
    end

    it "is the holder's lower limit for that kind" do
      lower = StoredFiles.config.image[:size] - 1
      stored_file = held_by_user_with_limits(image: { size: lower })

      expect(stored_file.limit_for(:size)).to eq(lower)
    end

    it "keeps the ceiling when the holder's limit is higher" do
      stored_file = held_by_user_with_limits(image: { size: StoredFiles.config.image[:size] + 1 })

      expect(stored_file.limit_for(:size)).to eq(StoredFiles.config.image[:size])
    end

    it "keeps the ceiling when the holder limits another kind" do
      stored_file = held_by_user_with_limits(pdf: { size: 1.megabyte })

      expect(stored_file.limit_for(:size)).to eq(StoredFiles.config.image[:size])
    end
  end

  describe "#begin_processing!" do
    it "moves a waiting file to processing and answers its revision" do
      stored_file = create(:stored_file, revision: 3)

      revision = stored_file.begin_processing!

      expect([ stored_file.reload.state, revision ]).to eq([ "processing", 3 ])
    end

    it "refuses a file that is no longer waiting" do
      stored_file = create(:stored_file, state: "ready")

      expect { stored_file.begin_processing! }.to raise_error(StoredFile::NotWaiting)
      expect(stored_file.reload.state).to eq("ready")
    end
  end

  describe "#bump_revision!" do
    it "moves the revision on in the database" do
      stored_file = create(:stored_file, revision: 3)

      stored_file.bump_revision!

      expect(stored_file.reload.revision).to eq(4)
    end
  end

  describe "the start of an attempt" do
    # The row as each attempt's cleaning finds it; `ending` may raise to end that attempt there.
    def rows_while_cleaning(stored_file, &ending)
      seen = []
      allow(StoredFile::Cleaning).to receive(:clean_image).and_wrap_original do |clean, *arguments, **options|
        seen << StoredFile.find(stored_file.id).slice(:processing_started_at, :updated_at)
        ending&.call
        clean.call(*arguments, **options)
      end
      seen
    end

    it "is stamped when the attempt starts, and updated_at keeps the claim's time" do
      claimed_at = 10.minutes.ago.change(usec: 0)
      stored_file, revision = travel_to(claimed_at) { processing_upload }
      seen = rows_while_cleaning(stored_file)

      before = Time.current
      stored_file.process(revision)

      expect(seen.sole["processing_started_at"]).to be_between(before, Time.current)
      expect(seen.sole["updated_at"]).to eq(claimed_at)
    end

    it "is not stamped on a row whose revision moved on" do
      stored_file, revision = processing_upload
      stored_file.bump_revision!

      stored_file.process(revision)

      expect(stored_file.reload.processing_started_at).to be_nil
    end

    it "is cleared when the attempt ends in a transient failure, and the retry stamps its own" do
      first_attempt = 10.minutes.ago.change(usec: 0)
      stored_file, revision = processing_upload
      attempts = 0
      seen = rows_while_cleaning(stored_file) { raise HotCell::TransientFailure, "restarting" if (attempts += 1) == 1 }

      travel_to(first_attempt) { expect { stored_file.process(revision) }.to raise_error(HotCell::TransientFailure) }
      stamp_after_failure = stored_file.reload.processing_started_at
      travel_to(first_attempt + 20.minutes) { stored_file.process(revision) }

      expect(stamp_after_failure).to be_nil
      expect(seen.map { |row| row["processing_started_at"] }).to eq([ first_attempt, first_attempt + 20.minutes ])
    end

    it "is cleared when a drawing stops at its deadline, so the retry waits unstamped" do
      stored_file, revision = processing_upload
      rows_while_cleaning(stored_file) { raise StoredFile::Cleaning::Refused.new(:too_large, deadline: true) }

      expect { stored_file.process(revision) }.to raise_error(StoredFile::Processing::SlowDrawing)
      expect(stored_file.reload).to have_attributes(state: "processing", processing_started_at: nil)
    end

    it "is kept when an unexpected error ends the attempt, so the sweep can find it" do
      freeze_time
      stored_file, revision = processing_upload
      rows_while_cleaning(stored_file) { raise "storage is down" }

      expect { stored_file.process(revision) }.to raise_error(RuntimeError, "storage is down")
      expect(stored_file.reload.processing_started_at).to eq(Time.current)
    end

    it "leaves a newer attempt's stamp when a stale attempt ends in a retry" do
      freeze_time
      stored_file, revision = processing_upload
      newer = 1.minute.from_now
      rows_while_cleaning(stored_file) do
        StoredFile.where(id: stored_file.id).update_all(revision: revision + 1, processing_started_at: newer)
        raise HotCell::TransientFailure, "restarting"
      end

      expect { stored_file.process(revision) }.to raise_error(HotCell::TransientFailure)
      expect(stored_file.reload.processing_started_at).to eq(newer)
    end
  end

  describe ".stuck" do
    it "is the files whose attempt started over 30 minutes ago, and those never started past sweep_after" do
      long_ago = StoredFiles.config.sweep_after.ago - 1.minute
      started = create(:stored_file, state: "processing", processing_started_at: 31.minutes.ago)
      never_started = travel_to(long_ago) { create(:stored_file, state: "processing") }
      create(:stored_file, state: "processing", processing_started_at: 29.minutes.ago)
      travel_to(31.minutes.ago) { create(:stored_file, state: "processing") }
      travel_to(long_ago) { create(:stored_file, state: "processing") }.update_columns(processing_started_at: 1.minute.ago)
      travel_to(long_ago) { create(:stored_file, state: "waiting") }
      create(:stored_file, state: "failed", processing_started_at: 31.minutes.ago)

      expect(described_class.stuck).to contain_exactly(started, never_started)
    end
  end

  describe "#fail_stuck!" do
    it "fails a file still processing at that revision and purges its raw upload" do
      stored_file, = processing_upload("raw")

      stored_file.fail_stuck!(stored_file.reload.revision)

      stored_file.reload
      expect([ stored_file.state, stored_file.failure, stored_file.upload.attached? ]).to eq([ "failed", "stuck", false ])
    end

    it "leaves a file whose revision moved on" do
      stored_file, = processing_upload("raw")
      read = stored_file.reload.revision
      stored_file.bump_revision!

      stored_file.fail_stuck!(read)

      expect([ stored_file.reload.state, stored_file.upload.attached? ]).to eq([ "processing", true ])
    end

    it "leaves a file that is already ready" do
      stored_file, = processing_upload("raw")
      StoredFile.where(id: stored_file.id).update_all(state: "ready")

      stored_file.fail_stuck!(stored_file.reload.revision)

      expect(stored_file.reload.state).to eq("ready")
    end
  end

  describe "the holder's refresh when processing concludes" do
    it "refreshes the document holding a file made ready, once" do
      document = create(:document)
      stored_file, revision = processing_upload(holder: document)

      expect { stored_file.process(revision) }.to have_broadcasted_to(document.to_gid_param).exactly(:once)
    end

    it "refreshes the document holding a file that fails, once" do
      document = create(:document)
      stored_file, revision = processing_upload(holder: document)

      expect { stored_file.fail_stuck!(revision) }.to have_broadcasted_to(document.to_gid_param).exactly(:once)
    end

    it "refreshes no other document" do
      other = create(:document)
      stored_file, revision = processing_upload(holder: create(:document))

      expect { stored_file.process(revision) }.not_to have_broadcasted_to(other.to_gid_param)
    end

    it "refreshes nothing when an edit moved the revision on while the file was being cleaned" do
      document = create(:document)
      stored_file, revision = processing_upload(holder: document)
      allow(StoredFile::Cleaning).to receive(:clean_image).and_wrap_original do |original, *args, **options|
        StoredFile.where(id: stored_file.id).update_all(revision: revision + 1)
        original.call(*args, **options)
      end

      expect { stored_file.process(revision) }.not_to have_broadcasted_to(document.to_gid_param)
    end

    it "refreshes nothing when a stale refusal writes nothing" do
      document = create(:document)
      stored_file, revision = processing_upload(holder: document)
      stored_file.bump_revision!

      expect { stored_file.fail_stuck!(revision) }.not_to have_broadcasted_to(document.to_gid_param)
    end

    it "refreshes nothing for a file no document holds yet" do
      stored_file, revision = processing_upload(holder: nil)
      allow(Turbo::StreamsChannel).to receive(:broadcast_refresh_to).and_call_original

      stored_file.process(revision)

      expect(Turbo::StreamsChannel).not_to have_received(:broadcast_refresh_to)
    end

    it "still makes the file ready when the refresh raises" do
      stored_file, revision = processing_upload(holder: create(:document))
      allow(Turbo::StreamsChannel).to receive(:broadcast_refresh_to).and_raise(RuntimeError, "cable down")

      stored_file.process(revision)

      expect([ stored_file.reload.state, stored_file.file.attached?, stored_file.upload.attached? ]).to eq([ "ready", true, false ])
    end
  end

  describe "a sealed upload" do
    it "becomes ready, the sealed blob itself its original and nothing left as its upload" do
      stored_file = sealed_upload
      sealed = stored_file.upload.blob

      perform_enqueued_jobs { stored_file.process(stored_file.revision) }

      stored_file.reload
      expect([ stored_file.state, stored_file.original.blob, stored_file.upload.attached? ]).to eq([ "ready", sealed, false ])
      expect(stored_file.original_content_type).to eq("image/jpeg")
      expect(stored_file.opened_original.read).to eq(fixture_bytes("gps.jpg"))
    end

    it "is never queued to be purged when it becomes the original" do
      stored_file = sealed_upload

      stored_file.process(stored_file.revision)

      expect(ActiveStorage::PurgeJob).not_to have_been_enqueued
    end

    it "has no original to open until it is ready" do
      stored_file = sealed_upload

      expect(stored_file.original).not_to be_attached
      expect { stored_file.opened_original }.to raise_error(StoredFile::Original::Unreadable, "no original attached")
    end

    it "is ready under the key it was sealed with when a newer key arrived before its cleaning" do
      stored_file = sealed_upload
      fingerprint = stored_file.original_key_fingerprint
      hold_a_newer_key

      stored_file.process(stored_file.revision)

      expect(stored_file.reload).to have_attributes(state: "ready", original_key_fingerprint: fingerprint)
      expect(StoredFile::Original.fingerprints.last).not_to eq(fingerprint)
      expect(stored_file.opened_original.read).to eq(fixture_bytes("gps.jpg"))
    end

    it "keeps no upload, original or fingerprint when its first cleaning is refused" do
      stored_file = sealed_upload("not an image")
      sealed = stored_file.upload.blob

      stored_file.process(stored_file.revision)

      stored_file.reload
      expect([ stored_file.state, stored_file.upload.attached?, stored_file.original.attached?, stored_file.original_key_fingerprint ]).to eq([ "failed", false, false, nil ])
      expect(sealed.service.exist?(sealed.key)).to be(false)
    end

    it "leaves no sealed bytes when the instance refusing it was read before it was sealed" do
      stale = create(:stored_file, state: "processing")
      expect(stale.upload).not_to be_attached
      sealed = StoredFile.find(stale.id).seal_upload!(StringIO.new(fixture_bytes("gps.jpg"))).upload.blob

      perform_enqueued_jobs { stale.fail_stuck!(stale.revision) }

      expect(stale.reload).to have_attributes(state: "failed", original_key_fingerprint: nil)
      expect(stale.upload).not_to be_attached
      expect(ActiveStorage::Blob.exists?(sealed.id)).to be(false)
      expect(sealed.service.exist?(sealed.key)).to be(false)
    end

    it "is refused as unreadable when its stored bytes changed" do
      stored_file = sealed_upload
      change_in_storage(stored_file.upload.blob)

      stored_file.process(stored_file.revision)

      expect(stored_file.reload).to have_attributes(state: "failed", failure: "source_unreadable")
    end

    it "is held to its size limit by its plain bytes, not its sealed ones" do
      size = fixture_bytes("gps.jpg").bytesize
      fits, over = [ size, size - 1 ].map { |limit| sealed_upload(workspace: create(:workspace, file_limits: { "image" => { "size" => limit } })) }
      allow(StoredFile::Cleaning).to receive(:clean_image).and_raise(StoredFile::Cleaning::Refused.new(:not_cleaned))

      [ fits, over ].each { |stored_file| stored_file.process(stored_file.revision) }

      expect([ fits.reload.failure, over.reload.failure ]).to eq([ "not_cleaned", "too_large" ])
    end

    it "is still sealed after a transient failure of the cell" do
      stored_file = sealed_upload
      sealed = stored_file.upload.blob
      allow(StoredFile::Cleaning).to receive(:clean_image).and_raise(HotCell::TransientFailure, "restarting")

      expect { stored_file.process(stored_file.revision) }.to raise_error(HotCell::TransientFailure)

      expect(stored_file.reload).to be_upload_sealed
      expect(stored_file.upload.blob).to eq(sealed)
      expect(stored_file.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
    end

    it "stays the winner's original when an older run loses the row to a newer revision" do
      stored_file = sealed_upload
      sealed = stored_file.upload.blob
      runs = 0
      allow(StoredFile::Cleaning).to receive(:clean_image).and_wrap_original do |clean, *arguments, **options|
        if (runs += 1) == 1
          StoredFile.find(stored_file.id).bump_revision!
          StoredFile.find(stored_file.id).then { |newer| newer.process(newer.revision) }
        end
        clean.call(*arguments, **options)
      end

      perform_enqueued_jobs { stored_file.process(stored_file.revision) }

      winner = StoredFile.find(stored_file.id)
      expect([ runs, winner.state, winner.original.blob ]).to eq([ 2, "ready", sealed ])
      expect(winner.opened_original.read).to eq(fixture_bytes("gps.jpg"))
      expect(winner.file.blob.service.exist?(winner.file.blob.key)).to be(true)
    end

    it "stays the upload when its run loses the row to a newer revision still processing" do
      stored_file = sealed_upload
      sealed = stored_file.upload.blob
      allow(StoredFile::Cleaning).to receive(:clean_image).and_wrap_original do |clean, *arguments, **options|
        StoredFile.find(stored_file.id).bump_revision!
        clean.call(*arguments, **options)
      end

      perform_enqueued_jobs { stored_file.process(stored_file.revision) }

      newer = StoredFile.find(stored_file.id)
      expect([ newer.state, newer.upload.blob, newer.original.attached? ]).to eq([ "processing", sealed, false ])
      expect(newer.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
    end

    it "is still the upload, and opens, when the transaction that made it ready rolls back" do
      stored_file = sealed_upload

      perform_enqueued_jobs do
        StoredFile.transaction do
          stored_file.process(stored_file.revision)
          raise ActiveRecord::Rollback
        end
      end

      after = StoredFile.find(stored_file.id)
      expect([ after.state, after.original.attached? ]).to eq([ "processing", false ])
      expect(after.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
    end
  end

  describe "a sealed upload whose key the app no longer holds" do
    def hold_only(*keys) = allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return(keys)

    def sealed_under_a_lost_key
      hold_only("a" * 32)
      sealed_upload.tap { hold_only("b" * 32) }
    end

    def expect_upload_kept(stored_file, sealed:, fingerprint:)
      expect(stored_file).to have_attributes(state: "failed", original_key_fingerprint: fingerprint)
      expect(stored_file.upload.blob).to eq(sealed)
      expect(sealed.service.exist?(sealed.key)).to be(true)
      expect(StoredFile::Original.unreadable_count).to eq(1)
    end

    it "fails as unreadable, keeping its upload and fingerprint, and is counted" do
      stored_file = sealed_under_a_lost_key
      sealed, fingerprint = stored_file.upload.blob, stored_file.original_key_fingerprint

      perform_enqueued_jobs { stored_file.process(stored_file.revision) }

      expect(stored_file.reload.failure).to eq("source_unreadable")
      expect_upload_kept(stored_file, sealed:, fingerprint:)
    end

    it "keeps them when it is refused for another reason" do
      stored_file = sealed_under_a_lost_key
      sealed, fingerprint = stored_file.upload.blob, stored_file.original_key_fingerprint

      perform_enqueued_jobs { stored_file.fail_stuck!(stored_file.revision) }

      expect(stored_file.reload.failure).to eq("stuck")
      expect_upload_kept(stored_file, sealed:, fingerprint:)
    end

    it "keeps them when the instance refusing it was read before it was sealed" do
      hold_only("a" * 32)
      stale = create(:stored_file, state: "processing")
      stored_file = StoredFile.find(stale.id).seal_upload!(StringIO.new(fixture_bytes("gps.jpg")))
      hold_only("b" * 32)

      perform_enqueued_jobs { stale.fail_stuck!(stale.revision) }

      expect_upload_kept(stale.reload, sealed: stored_file.upload.blob, fingerprint: stored_file.original_key_fingerprint)
    end

    it "opens again, and is no longer counted, once the key is held again" do
      stored_file = sealed_under_a_lost_key
      stored_file.process(stored_file.revision)
      hold_only("a" * 32, "b" * 32)

      expect(stored_file.reload.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
      expect(StoredFile::Original.unreadable_count).to eq(0)
    end

    it "is made ready by its owner cleaning it again once the key is held again" do
      stored_file = sealed_under_a_lost_key
      stored_file.process(stored_file.revision)
      hold_only("a" * 32, "b" * 32)

      perform_enqueued_jobs { stored_file.reload.reprocess!(by: stored_file.uploader) }

      expect(stored_file.reload).to have_attributes(state: "ready", failure: nil)
      expect(stored_file.opened_original.read).to eq(fixture_bytes("gps.jpg"))
      expect(StoredFile::Original.unreadable_count).to eq(0)
    end

    it "fails again, its upload and fingerprint kept, when it is cleaned again while the key is still missing" do
      stored_file = sealed_under_a_lost_key
      sealed, fingerprint = stored_file.upload.blob, stored_file.original_key_fingerprint
      revision = stored_file.revision
      stored_file.process(revision)

      perform_enqueued_jobs { stored_file.reload.reprocess!(by: stored_file.uploader) }

      expect(stored_file.reload).to have_attributes(failure: "source_unreadable", revision: revision + 1)
      expect_upload_kept(stored_file, sealed:, fingerprint:)
    end

    it "is purged, and no longer counted, once the file is released" do
      stored_file = sealed_under_a_lost_key
      sealed = stored_file.upload.blob
      stored_file.process(stored_file.revision)

      perform_enqueued_jobs { stored_file.reload.release! }

      expect(sealed.service.exist?(sealed.key)).to be(false)
      expect(ActiveStorage::Blob.exists?(sealed.id)).to be(false)
      expect(StoredFile::Original.unreadable_count).to eq(0)
    end
  end

  describe "a raw upload from the version before" do
    def raw_upload
      stored_file = create(:stored_file, state: "processing")
      blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg", identify: false)
      stored_file.upload = blob
      stored_file.save!(validate: false)
      stored_file.reload
    end

    it "becomes ready with a sealed original, its raw bytes purged" do
      stored_file = raw_upload
      raw = stored_file.upload.blob

      stored_file.process(stored_file.revision)

      stored_file.reload
      expect([ stored_file.state, stored_file.upload.attached?, raw.service.exist?(raw.key) ]).to eq([ "ready", false, false ])
      expect(stored_file.original.download).not_to include(fixture_bytes("gps.jpg").byteslice(0, 64))
      expect(stored_file.opened_original.read).to eq(fixture_bytes("gps.jpg"))
      expect(stored_file.original_key_fingerprint).to eq(StoredFile::Original.fingerprints.last)
    end
  end

  describe "a raw upload on a file that already has an original" do
    it "becomes the original, sealed, and the earlier one is purged" do
      stored_file = ready_stored_file
      earlier = stored_file.original.blob
      stored_file.update!(state: "processing", upload: { io: StringIO.new(fixture_bytes("alpha.png")), filename: "upload", content_type: "image/png", identify: false })

      perform_enqueued_jobs { stored_file.process(stored_file.revision) }

      expect(stored_file.reload.opened_original.read).to eq(fixture_bytes("alpha.png"))
      expect(earlier.service.exist?(earlier.key)).to be(false)
    end
  end

  describe "an SVG original" do
    def padded_to(size) = bar_svg(padding: size - bar_svg.bytesize)

    it "is drawn to a PNG, made ready with its sized copies like any image" do
      stored_file, revision = processing_upload(bar_svg, declared: "image/svg+xml")

      stored_file.process(revision)

      stored_file.reload
      expect([ stored_file.state, stored_file.original_content_type, stored_file.width, stored_file.height ]).to eq([ "ready", "image/svg+xml", 40, 20 ])
      expect([ stored_file.file.content_type, stored_file.file.filename.to_s, stored_file.file.blob.variant_records.count ]).to eq([ "image/png", "file.png", StoredFile::SIZES.size ])
    end

    it "is known by its bytes, so an SVG declared as a PNG is drawn" do
      stored_file, revision = processing_upload(bar_svg, declared: "image/png")

      stored_file.process(revision)

      expect([ stored_file.reload.original_content_type, stored_file.file.content_type ]).to eq([ "image/svg+xml", "image/png" ])
    end

    it "is known by its bytes, so a JPEG declared as an SVG is cleaned as a JPEG" do
      stored_file, revision = processing_upload(fixture_bytes("gps.jpg"), declared: "image/svg+xml")

      stored_file.process(revision)

      expect([ stored_file.reload.original_content_type, stored_file.file.content_type ]).to eq([ "image/jpeg", "image/jpeg" ])
    end

    it "keeps its title and description as the suggested alt, beside the details it held" do
      stored_file, revision = processing_upload(bar_svg, declared: "image/svg+xml", details: { "filename" => "bar.svg" })

      stored_file.process(revision)

      expect(stored_file.reload.details).to eq("filename" => "bar.svg", "alt" => "A red bar — Sales rose")
    end

    it "keeps its suggested alt to the text rules of every other detail" do
      title = "Sales\u202E#{"a" * StoredFile::Details::TEXT_LIMIT}"
      stored_file, revision = processing_upload(%(<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"><title>#{title}</title></svg>), declared: "image/svg+xml")

      stored_file.process(revision)

      expect(stored_file.reload.details["alt"]).to eq("Sales #{"a" * (StoredFile::Details::TEXT_LIMIT - 6)}")
    end

    it "is never read by exiftool" do
      allow(StoredFile::Details).to receive(:extract).and_call_original
      stored_file, revision = processing_upload(bar_svg, declared: "image/svg+xml")

      stored_file.process(revision)

      expect(StoredFile::Details).not_to have_received(:extract)
    end

    it "writes no alt into its node or its description" do
      project = create(:project)
      document = create(:resource, project:).resourceable
      stored_file = create(:stored_file, uploader: project.created_by, workspace: project.workspace)
      stored_file.upload.attach(io: StringIO.new(bar_svg), filename: "upload", content_type: "image/svg+xml")
      document.write(%(<action-text-attachment sgid="#{stored_file.attachable_sgid}" content-type="image/svg+xml" alt=""></action-text-attachment>),
                     by: project.created_by, workspace: project.workspace)

      stored_file.process(stored_file.reload.revision)

      expect([ stored_file.reload.state, stored_file.description, stored_nodes(document).sole["alt"] ]).to eq([ "ready", nil, "" ])
    end

    it "is refused as too large past the SVG limit, before it is drawn" do
      allow(StoredFile::SvgDrawing).to receive(:draw).and_call_original
      stored_file, revision = processing_upload(padded_to(StoredFiles.config.svg[:size] + 1), declared: "image/svg+xml")

      stored_file.process(revision)

      expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "too_large" ])
      expect(StoredFile::SvgDrawing).not_to have_received(:draw)
    end

    it "is refused as no PDF, never held to the SVG limit, when uploaded as a PDF" do
      stored_file, revision = processing_upload(padded_to(StoredFiles.config.svg[:size] + 1), declared: "application/pdf", kind: "pdf")

      stored_file.process(revision)

      expect(stored_file.reload.failure).to eq("not_allowed")
    end

    it "is drawn at exactly the SVG limit" do
      stored_file, revision = processing_upload(padded_to(StoredFiles.config.svg[:size]), declared: "image/svg+xml")

      stored_file.process(revision)

      expect(stored_file.reload.state).to eq("ready")
    end
  end

  describe "a workspace's own file limits" do
    it "makes limit_for the workspace's lowered size" do
      stored_file = create(:stored_file, workspace: create(:workspace, file_limits: { "image" => { "size" => 1_000 } }))

      expect(stored_file.limit_for(:size)).to eq(1_000)
    end

    it "makes limit_for 0 for a file type the workspace turned off" do
      stored_file = create(:stored_file, workspace: create(:workspace, file_limits: { "image" => { "enabled" => false } }))

      expect(stored_file.limit_for(:size)).to eq(0)
    end

    it "refuses a file over the workspace's lowered size that the app's own size would take" do
      stored_file, revision = processing_upload(workspace: create(:workspace, file_limits: { "image" => { "size" => 1_000 } }))

      stored_file.process(revision)

      expect(stored_file.reload).to have_attributes(state: "failed", failure: "too_large")
    end

    it "refuses a file over the workspace's lowered pixel cap that the app's own cap would take" do
      width, height = gps_drawn_size
      stored_file, revision = processing_upload(workspace: create(:workspace, file_limits: { "image" => { "pixels" => width * height - 1 } }))

      stored_file.process(revision)

      expect(stored_file.reload).to have_attributes(state: "failed", failure: "too_many_pixels")
    end

    it "keeps a file exactly at the workspace's pixel cap" do
      width, height = gps_drawn_size
      stored_file, revision = processing_upload(workspace: create(:workspace, file_limits: { "image" => { "pixels" => width * height } }))

      stored_file.process(revision)

      expect(stored_file.reload.state).to eq("ready")
    end

    it "fits a file within the workspace's lowered longest side" do
      width, height = gps_drawn_size
      half_the_longest_side = [ width, height ].max / 2
      stored_file, revision = processing_upload(workspace: create(:workspace, file_limits: { "image" => { "longest_side" => half_the_longest_side } }))

      stored_file.process(revision)

      expect(stored_file.reload).to have_attributes(state: "ready", width: width / 2, height: height / 2)
    end

    it "holds an SVG to the workspace's lowered SVG size" do
      workspace = create(:workspace, file_limits: { "svg" => { "size" => 200 } })
      stored_file, revision = processing_upload(bar_svg(padding: 500), declared: "image/svg+xml", workspace:)

      stored_file.process(revision)

      expect(stored_file.reload).to have_attributes(state: "failed", failure: "too_large")
    end

    it "refuses a kind with no cleaner yet, and keeps nothing of its upload" do
      stored_file, revision = processing_upload(Rails.root.join("spec/fixtures/files/avatar.png").binread, declared: "text/vtt", kind: "caption")

      stored_file.process(revision)

      expect(stored_file.reload).to have_attributes(state: "failed", failure: "not_allowed")
      expect(stored_file.upload.attached?).to be(false)
    end

    it "refuses a file whose file type was turned off after it was uploaded, and keeps nothing of its upload" do
      workspace = create(:workspace)
      stored_file, revision = processing_upload(workspace:)
      workspace.update!(file_limits: { "image" => { "enabled" => false } })

      stored_file.process(revision)

      expect(stored_file.reload).to have_attributes(state: "failed", failure: "file_type_turned_off")
      expect(stored_file.upload.attached?).to be(false)
    end

    it "refuses an SVG once the image file type is off" do
      workspace = create(:workspace, file_limits: { "image" => { "enabled" => false } })
      stored_file, revision = processing_upload(bar_svg, declared: "image/svg+xml", workspace:)

      stored_file.process(revision)

      expect(stored_file.reload.failure).to eq("file_type_turned_off")
    end

    it "refuses an SVG once SVGs alone are off" do
      workspace = create(:workspace, file_limits: { "svg" => { "enabled" => false } })
      svg, revision = processing_upload(bar_svg, declared: "image/svg+xml", workspace:)

      svg.process(revision)

      expect(svg.reload.failure).to eq("file_type_turned_off")
    end

    it "still takes a photo once SVGs alone are off" do
      workspace = create(:workspace, file_limits: { "svg" => { "enabled" => false } })
      photo, revision = processing_upload(workspace:)

      photo.process(revision)

      expect(photo.reload.state).to eq("ready")
    end

    it "refuses a PDF once PDFs alone are off" do
      workspace = create(:workspace, file_limits: { "pdf" => { "enabled" => false } })
      pdf, revision = processing_upload(fixture_bytes("sample.pdf"), declared: "application/pdf", workspace:, kind: "pdf")

      pdf.process(revision)

      expect(pdf.reload.failure).to eq("file_type_turned_off")
    end

    it "still takes a photo once PDFs alone are off" do
      workspace = create(:workspace, file_limits: { "pdf" => { "enabled" => false } })
      photo, revision = processing_upload(workspace:)

      photo.process(revision)

      expect(photo.reload.state).to eq("ready")
    end

    it "enqueues no reprocessing of a ready file when its workspace lowers a limit, and keeps its file" do
      workspace = create(:workspace)
      stored_file = ready_stored_file(workspace:)

      expect { workspace.update!(file_limits: { "image" => { "size" => 1, "pixels" => 1, "enabled" => false } }) }.not_to have_enqueued_job(StoredFile::ProcessJob)

      expect(stored_file.reload).to have_attributes(state: "ready", failure: nil)
      expect(stored_file.file).to be_attached
    end

    it "leaves a workspace logo's original under the app's limits when images are turned off and lowered" do
      workspace = create(:workspace, file_limits: { "image" => { "enabled" => false, "size" => 1_000, "pixels" => 1 } })
      stored_file, revision = processing_upload(workspace:, holder: workspace)

      stored_file.process(revision)

      expect(stored_file.reload.state).to eq("ready")
      expect(stored_file.limit_for(:size)).to eq(StoredFiles.config.image[:size])
    end

    it "leaves a project logo under the app's limits and its own 5 MB cap when images are turned off and lowered" do
      project = create(:project)
      project.workspace.update!(file_limits: { "image" => { "enabled" => false, "size" => 1_000, "pixels" => 1 } })
      logo = project.upload_logo!(StringIO.new(fixture_bytes("gps.jpg")), by: create(:user))

      logo.process(logo.revision)

      expect(logo.reload.state).to eq("ready")
      expect(logo.limit_for(:size)).to eq([ 5.megabytes, StoredFiles.config.image[:size] ].min)
    end

    it "governs a file a document holds, once the workspace turned its file type off" do
      workspace = create(:workspace, file_limits: { "image" => { "enabled" => false } })
      document = create(:document)
      stored_file = create(:stored_file, workspace:, holder: document)

      expect(stored_file.limit_for(:size)).to eq(0)
    end

    it "keeps the app's limits for a file that belongs to no workspace" do
      stored_file, revision = processing_upload(workspace: nil)

      stored_file.process(revision)

      expect(stored_file.reload.state).to eq("ready")
    end
  end

  describe "#sized" do
    def ready_file(width, height)
      stored_file = create(:stored_file, state: "ready")
      bytes = Vips::Image.black(width, height).write_to_buffer(".jpg")
      stored_file.file.attach(io: StringIO.new(bytes), filename: "file.jpg", content_type: "image/jpeg")
      stored_file
    end

    it "fits the file within the width asked for, on both sides" do
      stored_file = ready_file(400, 900)

      image = stored_file.sized(320).processed.image

      expect(image.blob.open { |file| Vips::Image.new_from_file(file.path).then { |vips| [ vips.width, vips.height ] } }).to eq([ 142, 320 ])
    end

    it "refuses a width that is not one of the stored sizes" do
      stored_file = ready_file(400, 900)

      expect { stored_file.sized(300) }.to raise_error(ArgumentError)
    end
  end

  describe "#preview_upload" do
    it "answers a waiting image's bytes and type" do
      stored_file = create(:stored_file, state: "waiting")
      stored_file.upload.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg")

      expect(stored_file.preview_upload.last).to eq("image/jpeg")
    end

    it "answers a sealed image's plain bytes and type" do
      expect(sealed_upload.preview_upload).to eq([ fixture_bytes("gps.jpg"), "image/jpeg" ])
    end

    it "answers nothing for a sealed image whose stored bytes changed" do
      stored_file = sealed_upload
      change_in_storage(stored_file.upload.blob)

      expect(stored_file.preview_upload).to be_nil
    end

    it "refuses a waiting PDF row, whatever type its upload declares, without downloading its upload" do
      stored_file = create(:stored_file, kind: "pdf", state: "waiting")
      stored_file.upload.attach(io: StringIO.new("opaque bytes"), filename: "upload", content_type: "application/octet-stream")
      allow(stored_file.upload.blob).to receive(:download).and_raise("downloaded")

      expect(stored_file.preview_upload).to be_nil
    end

    it "refuses an image row whose upload is declared a PDF without downloading it" do
      stored_file = create(:stored_file, state: "waiting")
      stored_file.upload.attach(io: StringIO.new("%PDF-1.4"), filename: "upload", content_type: "application/pdf")
      allow(stored_file.upload.blob).to receive(:download).and_raise("downloaded")

      expect(stored_file.preview_upload).to be_nil
    end
  end
end
