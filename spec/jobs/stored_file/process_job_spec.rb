require "rails_helper"

RSpec.describe StoredFile::ProcessJob do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def processing_upload(bytes = fixture_bytes("gps.jpg"), content_type: "image/jpeg", **attributes)
    stored_file = create(:stored_file, **attributes)
    stored_file.upload.attach(io: StringIO.new(bytes), filename: "upload", content_type:)
    [ stored_file, stored_file.begin_processing! ]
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

  it "records the cleaned size and what the original was sealed as" do
    stored_file, revision = processing_upload

    described_class.perform_now(stored_file, revision)

    stored_file.reload
    expect([ stored_file.width, stored_file.height ]).to eq([ 1200, 1600 ])
    expect(stored_file.original_content_type).to eq("image/jpeg")
    expect(stored_file.original_key_fingerprint).to eq(StoredFile::Original.fingerprint(StoredFile::Original.key))
  end

  it "keeps a PNG with transparency as file.png" do
    stored_file, revision = processing_upload(fixture_bytes("alpha.png"), content_type: "image/png")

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
    stored_file, revision = processing_upload("\0" * (20.megabytes + 1))
    stored_file.upload.blob.update_column(:byte_size, 1)
    allow(StoredFile::Cleaning).to receive(:clean_image).and_call_original

    described_class.perform_now(stored_file, revision)

    expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "too_large" ])
    expect(StoredFile::Cleaning).not_to have_received(:clean_image)
  end

  it "fails a PDF closed, since only images are processed so far" do
    stored_file, revision = processing_upload("%PDF-1.7\n%%EOF\n", content_type: "application/pdf", kind: "pdf")

    described_class.perform_now(stored_file, revision)

    expect([ stored_file.reload.state, stored_file.failure ]).to eq([ "failed", "not_allowed" ])
    expect(stored_file.upload).not_to be_attached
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

  it "runs on the stored_files queue" do
    expect(described_class.new.queue_name).to eq("stored_files")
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
end
