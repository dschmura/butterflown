require "rails_helper"

RSpec.describe StoredFile::ProcessJob do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  it "pins enqueue_after_transaction_commit, even in an app whose jobs enqueue at once" do
    app_default = ActiveJob::Base.enqueue_after_transaction_commit
    ActiveJob::Base.enqueue_after_transaction_commit = false

    after_commit = described_class.enqueue_after_transaction_commit

    expect(after_commit).to be(true)
  ensure
    ActiveJob::Base.enqueue_after_transaction_commit = app_default
  end

  it "makes a waiting upload ready" do
    stored_file, revision = processing_upload

    described_class.perform_now(stored_file, revision)

    stored_file.reload
    aggregate_failures do
      expect(stored_file.state).to eq("ready")
      expect(stored_file.file.filename.to_s).to eq("file.jpg")
      expect(stored_file.original.filename.to_s).to eq("original")
      expect(StoredFile::Original.decrypt(stored_file.original.download, stored_file_id: stored_file.id)).to eq(fixture_bytes("gps.jpg"))
      expect(stored_file.upload).not_to be_attached
      expect(stored_file.details).to be_present
    end
  end

  it "seals the original with encrypt_file from the upload's temporary copy, never with the whole-string encrypt" do
    stored_file, revision = processing_upload
    allow(StoredFile::Original).to receive(:encrypt_file).and_call_original
    allow(StoredFile::Original).to receive(:encrypt).and_call_original

    described_class.perform_now(stored_file, revision)

    expect(stored_file.reload.state).to eq("ready")
    expect(StoredFile::Original).to have_received(:encrypt_file).with(a_string_matching(/stored_file/), stored_file_id: stored_file.id).once
    expect(StoredFile::Original).not_to have_received(:encrypt)
  end

  it "records the cleaned size and what the original was sealed as" do
    stored_file, revision = processing_upload

    described_class.perform_now(stored_file, revision)

    stored_file.reload
    expect([ stored_file.width, stored_file.height ]).to eq([ 1200, 1600 ])
    expect(stored_file.original_content_type).to eq("image/jpeg")
    expect(stored_file.original_key_fingerprint).to eq(StoredFile::Original.fingerprint(StoredFile::Original.key))
  end

  it "keeps a PNG with transparency as file.png" do
    stored_file, revision = processing_upload(fixture_bytes("alpha.png"), declared: "image/png")

    described_class.perform_now(stored_file, revision)

    expect(stored_file.reload.file.filename.to_s).to eq("file.png")
  end

  it "adds what the file says to the original name its details already hold" do
    stored_file, revision = processing_upload(fixture_bytes("details.jpg"), details: { "filename" => "harbour.jpg" })

    described_class.perform_now(stored_file, revision)

    expect(stored_file.reload.details).to include("filename" => "harbour.jpg", "title" => "Harbour at dusk")
    expect(StoredFile.connection.select_value("SELECT details FROM stored_files WHERE id = #{stored_file.id}")).not_to include("Harbour")
  end

  it "fails a refused image with its reason, and still purges the upload" do
    stored_file, revision = processing_upload(fixture_bytes("gps.jpg").byteslice(0, 40))

    described_class.perform_now(stored_file, revision)

    stored_file.reload
    expect([ stored_file.state, stored_file.failure ]).to eq([ "failed", "not_cleaned" ])
    expect([ stored_file.upload, stored_file.file, stored_file.original ]).to all(satisfy { |attached| !attached.attached? })
  end

  it "refuses a stored file larger than its ceiling on the stored size, even when the declared size was smaller" do
    stored_file, revision = processing_upload("\0" * (StoredFiles.config.image[:size] + 1))
    stored_file.upload.blob.update_column(:byte_size, 1)
    allow(StoredFile::Cleaning).to receive(:clean_image).and_call_original

    described_class.perform_now(stored_file, revision)

    expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "too_large" ])
    expect(StoredFile::Cleaning).not_to have_received(:clean_image)
  end

  describe "a PDF" do
    include QpdfHelpers

    def processing_pdf(bytes = sample_pdf, **attributes) = processing_upload(bytes, declared: "application/pdf", kind: "pdf", **attributes)

    it "makes a waiting PDF ready as a cleaned file.pdf, with its original sealed and no sized copies" do
      stored_file, revision = processing_pdf

      described_class.perform_now(stored_file, revision)

      stored_file.reload
      aggregate_failures do
        expect([ stored_file.state, stored_file.original_content_type, stored_file.width, stored_file.height ]).to eq([ "ready", "application/pdf", nil, nil ])
        expect([ stored_file.file.filename.to_s, stored_file.file.content_type ]).to eq([ "file.pdf", "application/pdf" ])
        expect(pdf_trailer(stored_file.file.download)).not_to have_key("/Info")
        expect(StoredFile::Original.decrypt(stored_file.original.download, stored_file_id: stored_file.id)).to eq(sample_pdf)
        expect(stored_file.file.blob.variant_records).to be_empty
        expect(stored_file.upload).not_to be_attached
      end
    end

    it "reads no details from a PDF, keeping the name its details already hold" do
      stored_file, revision = processing_pdf(details: { "filename" => "minutes.pdf" })
      allow(StoredFile::Details).to receive(:extract).and_call_original

      described_class.perform_now(stored_file, revision)

      expect(stored_file.reload.details).to eq("filename" => "minutes.pdf")
      expect(StoredFile::Details).not_to have_received(:extract)
    end

    it "fails a PDF that needs a password as locked, and purges its upload" do
      stored_file, revision = processing_pdf(sample_pdf_with_password)

      described_class.perform_now(stored_file, revision)

      expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "locked" ])
      expect([ stored_file.upload, stored_file.file, stored_file.original ]).to all(satisfy { |attached| !attached.attached? })
    end

    it "fails bytes that are not a PDF as not_allowed" do
      stored_file, revision = processing_pdf(fixture_bytes("gps.jpg"))

      described_class.perform_now(stored_file, revision)

      expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "not_allowed" ])
    end

    it "fails a PDF qpdf cannot read as not_cleaned" do
      stored_file, revision = processing_pdf("%PDF-1.7\nnot a pdf at all\n")

      described_class.perform_now(stored_file, revision)

      expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "not_cleaned" ])
    end

    it "refuses a PDF past the PDF ceiling on the stored size, even when the declared size was smaller, without cleaning it" do
      stored_file, revision = processing_pdf
      stored_file.upload.blob.upload(StringIO.new("%PDF-1.7\n" + ("\0" * StoredFiles.config.pdf[:size])))
      allow(StoredFile::PdfCleaning).to receive(:clean).and_call_original

      described_class.perform_now(stored_file, revision)

      expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "too_large" ])
      expect(StoredFile::PdfCleaning).not_to have_received(:clean)
    end

    it "refuses a PDF whose cleaned copy is past its limit as too_large, making and attaching nothing" do
      holder = create(:user)
      stored_file, revision = processing_pdf(holder:, uploader: holder)
      allow(stored_file.holder).to receive(:stored_file_limits).and_return(pdf: { size: 1.kilobyte })
      grown = StoredFile::Cleaning::Cleaned.new(bytes: "%PDF-1.7\n" + ("\0" * 2.kilobytes), content_type: "application/pdf", extension: "pdf", width: nil, height: nil)
      allow(StoredFile::PdfCleaning).to receive(:clean).and_return(grown)
      allow(ActiveStorage::Blob).to receive(:create_and_upload!).and_call_original

      described_class.perform_now(stored_file, revision)

      expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "too_large" ])
      expect(ActiveStorage::Blob).not_to have_received(:create_and_upload!)
      expect([ stored_file.upload, stored_file.file, stored_file.original ]).to all(satisfy { |attached| !attached.attached? })
    end

    it "keeps a PDF processing with its upload, and retries, when the cell fails transiently" do
      stored_file, revision = processing_pdf
      allow(StoredFile::PdfCleaning).to receive(:clean).and_raise(HotCell::TransientFailure, "restarting")

      described_class.perform_now(stored_file, revision)

      expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "processing", nil ])
      expect(stored_file.upload).to be_attached
      expect(described_class).to have_been_enqueued.with(stored_file, revision)
    end
  end

  def cell_header_failing(*failures)
    cell = Class.new { def self.name = "ActiveStorage::HotCell::Client::Transformers::Image::Vips" }
    allow(ActiveStorage).to receive(:variant_transformer).and_return(cell)
    allow(StoredFiles::HotCell::Images::Header).to receive(:perform_in_hotcell).and_raise(*failures)
  end

  it "keeps the file processing with its upload, and retries, when the cell fails transiently" do
    stored_file, revision = processing_upload
    cell_header_failing(HotCell::TransientFailure.new("restarting"))

    described_class.perform_now(stored_file, revision)

    stored_file.reload
    expect([ stored_file.state, stored_file.failure ]).to eq([ "processing", nil ])
    expect(stored_file.upload).to be_attached
    expect(described_class).to have_been_enqueued.with(stored_file, revision)
  end

  it "makes the file ready when a retry at the same revision finds the cell back" do
    stored_file, revision = processing_upload
    cleanings = 0
    allow(StoredFile::Cleaning).to receive(:clean_image).and_wrap_original do |clean, *arguments, **options|
      raise HotCell::TransientFailure, "restarting" if (cleanings += 1) == 1

      clean.call(*arguments, **options)
    end

    perform_enqueued_jobs { described_class.perform_later(stored_file, revision) }

    expect(stored_file.reload.state).to eq("ready")
    expect(StoredFile::Cleaning).to have_received(:clean_image).twice
  end

  it "retries a transient failure while making the sized copies" do
    stored_file, revision = processing_upload
    transforms = 0
    allow(ActiveStorage::Transformers::Vips).to receive(:new).and_wrap_original do |transformer, *arguments, **options|
      raise HotCell::TransientFailure, "full" if (transforms += 1) == 2

      transformer.call(*arguments, **options)
    end

    described_class.perform_now(stored_file, revision)

    expect(stored_file.reload.state).to eq("processing")
    expect(stored_file.upload).to be_attached
    expect(described_class).to have_been_enqueued.with(stored_file, revision)
  end

  it "fails the file as cleaner_unavailable, and purges its upload, once the last attempt fails transiently" do
    stored_file, revision = processing_upload
    cell_header_failing(HotCell::TransientFailure.new("restarting"))

    perform_enqueued_jobs { described_class.perform_later(stored_file, revision) }

    stored_file.reload
    expect([ stored_file.state, stored_file.failure ]).to eq([ "failed", "cleaner_unavailable" ])
    expect(stored_file.upload).not_to be_attached
    expect(StoredFiles::HotCell::Images::Header).to have_received(:perform_in_hotcell).exactly(5).times
  end

  it "waits less, across all its retries, than a processing row takes to count as stuck" do
    stored_file, revision = processing_upload
    cell_header_failing(HotCell::TransientFailure.new("restarting"))
    waits = []
    record_wait = ->(*, payload) { waits << payload[:wait] }

    ActiveSupport::Notifications.subscribed(record_wait, "enqueue_retry.active_job") do
      perform_enqueued_jobs { described_class.perform_later(stored_file, revision) }
    end

    expect(waits.size).to eq(4)
    expect(waits.sum).to be < 10.minutes.to_i
    expect(10.minutes).to be < StoredFile::STUCK_AFTER
  end

  it "fails a permanent cell failure at once, without a retry" do
    stored_file, revision = processing_upload
    cell_header_failing(HotCell::PermanentFailure.new("unreadable"))

    described_class.perform_now(stored_file, revision)

    expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "not_cleaned" ])
    expect(stored_file.upload).not_to be_attached
    expect(described_class).not_to have_been_enqueued
  end

  describe "an SVG whose drawing hits the deadline" do
    def slow_svg_upload = processing_upload(%(<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"/>), declared: "image/svg+xml")

    def drawings_stopped_at_the_deadline
      allow(StoredFile::SvgDrawing).to receive(:draw).and_raise(StoredFile::Cleaning::Refused.new(:too_large, deadline: true))
    end

    it "keeps the file processing with its upload, and retries once after five minutes, on the first deadline" do
      stored_file, revision = slow_svg_upload
      drawings_stopped_at_the_deadline

      waits = []
      ActiveSupport::Notifications.subscribed(->(*, payload) { waits << payload[:wait] }, "enqueue_retry.active_job") do
        described_class.perform_now(stored_file, revision)
      end

      expect(waits.size).to eq(1)
      expect(waits.first).to be_between(5.minutes.to_i, 6.minutes.to_i)
      expect(described_class).to have_been_enqueued.with(stored_file, revision)
      expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "processing", nil ])
      expect(stored_file.upload).to be_attached
    end

    it "makes the file ready when the retry draws within the deadline" do
      stored_file, revision = slow_svg_upload
      drawings = 0
      allow(StoredFile::SvgDrawing).to receive(:draw).and_wrap_original do |draw, *arguments, **options|
        raise StoredFile::Cleaning::Refused.new(:too_large, deadline: true) if (drawings += 1) == 1

        draw.call(*arguments, **options)
      end

      perform_enqueued_jobs { described_class.perform_later(stored_file, revision) }

      expect(stored_file.reload.state).to eq("ready")
    end

    it "fails the file as too_large, purging its upload, at the second deadline, and never draws a third time" do
      stored_file, revision = slow_svg_upload
      drawings_stopped_at_the_deadline

      perform_enqueued_jobs { described_class.perform_later(stored_file, revision) }

      stored_file.reload
      expect([ stored_file.state, stored_file.failure ]).to eq([ "failed", "too_large" ])
      expect(stored_file.upload).not_to be_attached
      expect(StoredFile::SvgDrawing).to have_received(:draw).twice
    end

    it "enqueues the retry behind every first run, and a fresh upload with no priority of its own" do
      stored_file, revision = slow_svg_upload
      drawings_stopped_at_the_deadline

      described_class.perform_later(stored_file, revision)
      fresh = enqueued_jobs.last
      clear_enqueued_jobs
      described_class.perform_now(stored_file, revision)

      expect(fresh["priority"]).to be_nil
      expect(enqueued_jobs.last["priority"]).to eq(10)
    end

    it "gives each error its own count: transient failures between deadlines draw at most six times, then fail too_large" do
      stored_file, revision = slow_svg_upload
      drawings = 0
      allow(StoredFile::SvgDrawing).to receive(:draw) do
        drawings += 1
        raise StoredFile::Cleaning::Refused.new(:too_large, deadline: true) if [ 1, 6 ].include?(drawings)

        raise HotCell::TransientFailure, "restarting"
      end

      perform_enqueued_jobs { described_class.perform_later(stored_file, revision) }

      expect([ stored_file.reload.state, stored_file.failure, drawings ]).to eq([ "failed", "too_large", 6 ])
    end

    it "reports the file's id, and nothing the uploader wrote, when the retries run out" do
      stored_file, revision = slow_svg_upload
      drawings_stopped_at_the_deadline
      allow(Rails.error).to receive(:report)

      perform_enqueued_jobs { described_class.perform_later(stored_file, revision) }

      expect(Rails.error).to have_received(:report)
        .with(an_instance_of(StoredFile::Processing::SlowDrawing), handled: true, severity: :warning, context: { stored_file_id: stored_file.id }, source: "stored_file.process")
    end

    it "fails a drawing refused for its size at once, without a retry" do
      stored_file, revision = slow_svg_upload
      allow(StoredFile::SvgDrawing).to receive(:draw).and_raise(StoredFile::Cleaning::Refused.new(:too_large))

      described_class.perform_now(stored_file, revision)

      expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "too_large" ])
      expect(described_class).not_to have_been_enqueued
    end
  end

  def editing_while_cleaning(stored_file)
    allow(StoredFile::Cleaning).to receive(:clean_image).and_wrap_original do |clean, *arguments, **options|
      StoredFile.find(stored_file.id).bump_revision!
      clean.call(*arguments, **options)
    end
  end

  # Another run reaches the commit while this one is still cleaning, as when the concurrency lock lapses.
  def winning_while_cleaning(stored_file, edit:)
    won = false
    allow(StoredFile::Cleaning).to receive(:clean_image).and_wrap_original do |clean, *arguments, **options|
      unless won
        won = true
        winner = StoredFile.find(stored_file.id)
        winner.process(edit ? StoredFile.find(stored_file.id).tap(&:bump_revision!).revision : winner.revision)
      end
      clean.call(*arguments, **options)
    end
  end

  def expect_only_the_winners_bytes(stored_file)
    stored_file.reload
    expect([ stored_file.state, stored_file.file.attached?, stored_file.original.attached? ]).to eq([ "ready", true, true ])
    kept = [ stored_file.file.blob, stored_file.original.blob ] + stored_file.file.blob.variant_records.map { |record| record.image.blob }
    expect(stored_file.file.download).to start_with("\xFF\xD8".b)
    expect(StoredFile::Original.decrypt(stored_file.original.download, stored_file_id: stored_file.id)).to eq(fixture_bytes("gps.jpg"))
    expect(ActiveStorage::Blob.where.not(id: kept.map(&:id))).to be_empty
  end

  it "leaves the winner's file and original when a duplicate run at the same revision loses" do
    stored_file, revision = processing_upload
    winning_while_cleaning(stored_file, edit: false)

    described_class.perform_now(stored_file, revision)

    expect_only_the_winners_bytes(stored_file)
  end

  it "leaves the winner's file and original when a newer revision wins over a stale run" do
    stored_file, revision = processing_upload
    winning_while_cleaning(stored_file, edit: true)

    described_class.perform_now(stored_file, revision)

    expect_only_the_winners_bytes(stored_file)
  end

  it "discards its work when the revision moved" do
    stored_file, revision = processing_upload
    editing_while_cleaning(stored_file)

    described_class.perform_now(stored_file, revision)

    stored_file.reload
    expect(stored_file.state).to eq("processing")
    expect([ stored_file.file, stored_file.original ]).to all(satisfy { |attached| !attached.attached? })
    expect(stored_file.upload).to be_attached
  end

  it "records no refusal once the revision moved, and keeps the upload for the newer run" do
    stored_file, revision = processing_upload(fixture_bytes("gps.jpg").byteslice(0, 40))
    editing_while_cleaning(stored_file)

    described_class.perform_now(stored_file, revision)

    stored_file.reload
    expect([ stored_file.state, stored_file.failure ]).to eq([ "processing", nil ])
    expect(stored_file.upload).to be_attached
  end

  it "exits without reading bytes when the row has moved on" do
    stored_file, revision = processing_upload
    stored_file.update!(state: "ready")
    allow(StoredFile::Cleaning).to receive(:clean_image).and_call_original

    described_class.perform_now(stored_file, revision)

    expect(StoredFile::Cleaning).not_to have_received(:clean_image)
    expect(stored_file.reload.upload).to be_attached
  end

  it "exits without reading bytes when an edit moved the revision before it ran" do
    stored_file, revision = processing_upload
    stored_file.bump_revision!
    allow(StoredFile::Cleaning).to receive(:clean_image).and_call_original

    described_class.perform_now(stored_file, revision)

    expect(StoredFile::Cleaning).not_to have_received(:clean_image)
    expect(stored_file.reload.state).to eq("processing")
  end

  it "fails a retry that finds processing with no upload" do
    stored_file, revision = processing_upload
    stored_file.upload.purge

    described_class.perform_now(stored_file, revision)

    expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "no_upload" ])
  end

  describe "a copy" do
    # As copy_for leaves it: processing, naming its source, with no upload of its own.
    def processing_copy(source, holder: create(:user))
      copy = create(:stored_file, state: "processing", copied_from: source, workspace: source.workspace, holder:, uploader: source.uploader, kind: source.kind)
      [ copy, copy.revision ]
    end

    it "fails a copy whose source is gone" do
      source = ready_stored_file(workspace: create(:workspace))
      copy, revision = processing_copy(source)
      source.release!
      copy.reload

      described_class.perform_now(copy, revision)

      expect([ copy.reload.state, copy.failure, copy.copied_from_id ]).to eq([ "failed", "no_upload", nil ])
    end

    it "fails a copy whose source's original does not open, and reports it" do
      source = ready_stored_file(workspace: create(:workspace))
      copy, revision = processing_copy(source)
      source.original.attach(io: StringIO.new(StoredFile::Original.encrypt("bytes", stored_file_id: source.id + 1)), **StoredFile::Original::STORED_AS)
      allow(Rails.error).to receive(:report)

      described_class.perform_now(copy, revision)

      expect([ copy.reload.state, copy.failure ]).to eq([ "failed", "source_unreadable" ])
      expect(Rails.error).to have_received(:report).with(an_instance_of(StoredFile::Original::Unreadable), hash_including(context: { stored_file_id: copy.id }))
    end

    it "fails a copy whose source's original was changed in storage, and reports it" do
      source = ready_stored_file(workspace: create(:workspace))
      copy, revision = processing_copy(source)
      stored = ActiveStorage::Blob.service.path_for(source.original.key)
      File.binwrite(stored, File.binread(stored).reverse)
      allow(Rails.error).to receive(:report)

      described_class.perform_now(copy, revision)

      expect([ copy.reload.state, copy.failure ]).to eq([ "failed", "source_unreadable" ])
      expect(Rails.error).to have_received(:report).with(an_instance_of(StoredFile::Original::Unreadable), hash_including(context: { stored_file_id: copy.id }))
    end

    it "refuses a copy over the size limit at job time" do
      workspace = create(:workspace)
      copy, revision = processing_copy(ready_stored_file(workspace:), holder: create(:document))
      workspace.update!(file_limits: { "image" => { "size" => fixture_bytes("gps.jpg").bytesize - 1 } })
      copy.reload

      described_class.perform_now(copy, revision)

      expect([ copy.reload.state, copy.failure ]).to eq([ "failed", "too_large" ])
    end

    it "re-reads its source when a retry at the same revision finds the cell back" do
      source = ready_stored_file(workspace: create(:workspace))
      copy, revision = processing_copy(source)
      cleanings = 0
      allow(StoredFile::Cleaning).to receive(:clean_image).and_wrap_original do |clean, *arguments, **options|
        raise HotCell::TransientFailure, "restarting" if (cleanings += 1) == 1

        clean.call(*arguments, **options)
      end
      allow(StoredFile::Original).to receive(:decrypt_file).and_call_original
      allow(StoredFile::Original).to receive(:decrypt).and_call_original

      perform_enqueued_jobs { described_class.perform_later(copy, revision) }

      expect(copy.reload.state).to eq("ready")
      expect(StoredFile::Original).to have_received(:decrypt_file).with(anything, stored_file_id: source.id).twice
      expect(StoredFile::Original).not_to have_received(:decrypt)
    end

    it "makes a copy of a copy ready from its own source, sealed under its own id" do
      first, first_revision = processing_copy(ready_stored_file(workspace: create(:workspace)))
      described_class.perform_now(first, first_revision)
      second, revision = processing_copy(first.reload)

      described_class.perform_now(second, revision)

      expect([ second.reload.state, second.copied_from ]).to eq([ "ready", first ])
      expect(StoredFile::Original.decrypt(second.original.download, stored_file_id: second.id)).to eq(fixture_bytes("gps.jpg"))
    end
  end

  it "stores the four sized copies" do
    stored_file, revision = processing_upload

    described_class.perform_now(stored_file, revision)

    stored_file.reload
    expect(StoredFile::SIZES.map { |width| stored_file.sized(width).processed? }).to all(be(true))
    expect(stored_file.file.blob.variant_records.count).to eq(StoredFile::SIZES.size)
  end

  def avatar_upload(edits)
    user = create(:user)
    processing_upload(Vips::Image.black(400, 300).write_to_buffer(".jpg"), uploader: user, holder: user, edits:)
  end

  def public_size(stored_file) = Vips::Image.new_from_buffer(stored_file.public_variant.download, "").then { |image| [ image.width, image.height ] }

  it "applies the crop to make the public avatar" do
    stored_file, revision = avatar_upload("crop" => { "x" => 0, "y" => 0, "w" => 100, "h" => 100 })

    described_class.perform_now(stored_file, revision)

    stored_file.reload
    expect(stored_file.public_variant.processed?).to be(true)
    expect(public_size(stored_file)).to eq([ 100, 100 ])
  end

  it "makes a centred square the public avatar when the crop does not fit the file" do
    stored_file, revision = avatar_upload("crop" => { "x" => 350, "y" => 0, "w" => 100, "h" => 100 })

    described_class.perform_now(stored_file, revision)

    expect(public_size(stored_file.reload)).to eq([ 300, 300 ])
  end

  it "makes no public variant for a file a document holds" do
    document = create(:document)
    stored_file, revision = processing_upload(holder: document, edits: { "crop" => { "x" => 0, "y" => 0, "w" => 10, "h" => 10 } })

    described_class.perform_now(stored_file, revision)

    expect(stored_file.reload.public_variant).to be_nil
  end

  it "runs one job at a time for each stored file" do
    stored_file = create(:stored_file)

    keys = [ described_class.new(stored_file, 1), described_class.new(stored_file, 2), described_class.new(create(:stored_file), 1) ].map(&:concurrency_key)

    expect([ described_class.concurrency_limit, described_class.concurrency_duration ]).to eq([ 1, 30.minutes ])
    expect(keys.first).to eq(keys.second)
    expect(keys.first).not_to eq(keys.third)
  end

  it "is discarded when its stored file is gone" do
    stored_file = create(:stored_file)
    described_class.perform_later(stored_file, 0)
    stored_file.destroy!

    expect { perform_enqueued_jobs(only: described_class) }.not_to raise_error
  end

  it "queues a recording of sound on stored_files_media, a video on stored_files_video, and any other kind on stored_files" do
    stored_files = %w[audio video image pdf].index_with { |kind| create(:stored_file, kind:) }

    queued = stored_files.transform_values { |stored_file| described_class.perform_later(stored_file, 1).queue_name }

    expect(queued).to eq("audio" => "stored_files_media", "video" => "stored_files_video", "image" => "stored_files", "pdf" => "stored_files")
  end

  %w[stored_files_media stored_files_video].each do |queue|
    it "has a worker of its own, one thread, polling #{queue} in every environment" do
      queue_config = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/queue.yml"))

      polling = %w[development test production].map { |environment| queue_config.fetch(environment).fetch("workers").select { Array(it["queues"]).include?(queue) } }

      expect(polling.map { |workers| workers.map { it.values_at("queues", "threads") } }).to all(eq([ [ [ queue ], 1 ] ]))
    end
  end
end
