require "rails_helper"

# A recording's way from upload to ready, through the real ffmpeg the audio fixtures are made with.
RSpec.describe StoredFile, "processing a recording", media_tools: %w[ffmpeg ffprobe exiftool] do
  include StoredFileFixtures
  include ActiveJob::TestHelper

  before(:context) do
    @made_recordings = Dir.mktmpdir("recordings")
    system("sh", Rails.root.join("spec/fixtures/files/stored_files/audio/make.sh").to_s, @made_recordings, out: File::NULL, exception: true)
  end

  after(:context) { FileUtils.remove_entry(@made_recordings) }

  def recording_bytes(name) = File.binread(File.join(@made_recordings, name))

  def processing_recording(name, **attributes)
    processing_upload(recording_bytes(name), declared: "audio/mp4", kind: "audio", **attributes)
  end

  it "makes a waiting recording ready as file.m4a, with no size and no sized copies" do
    stored_file, revision = processing_recording("tagged.m4a")

    stored_file.process(revision)

    stored_file.reload
    aggregate_failures do
      expect(stored_file).to have_attributes(state: "ready", width: nil, height: nil)
      expect(stored_file.file.blob).to have_attributes(filename: ActiveStorage::Filename.new("file.m4a"), content_type: "audio/mp4")
      expect(stored_file.file.blob.metadata).to include("analyzed" => true)
      expect(stored_file.file.blob.metadata.keys).not_to include("width", "height")
      expect(stored_file.file.blob.variant_records).to be_empty
      expect(stored_file.upload).not_to be_attached
    end
  end

  # The cleaned file as the cleaner handed it, and the checksum of the file it wrote, taken before the caller discards it.
  def watching_cleaned(&after)
    seen = {}
    allow(StoredFile::AudioCleaning).to receive(:clean).and_wrap_original do |original, *args, **options|
      original.call(*args, **options).tap { |cleaned| seen.merge!(path: cleaned.path, checksum: Digest::MD5.file(cleaned.path).base64digest) }.tap { after&.call }
    end
    seen
  end

  # The bytes of each file a picture was taken from, as processing asks ffmpeg for one.
  def picture_sources
    sources = []
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original do |original, source, output, args|
      sources << File.binread(source) if args.include?("image2")
      original.call(source, output, args)
    end
    sources
  end

  def cover_of(stored_file) = stored_file.children.find_by(slot: "cover")

  it "makes a recording's attached picture a hidden cover child, from the upload's bytes, cleaned through the image path" do
    stored_file, revision = processing_recording("tagged.mp3")
    sources = picture_sources
    allow(StoredFile::Cleaning).to receive(:clean_image).and_call_original

    perform_enqueued_jobs(only: StoredFile::ProcessJob) { stored_file.process(revision) }

    expect(stored_file.reload.state).to eq("ready")
    expect(cover_of(stored_file)).to have_attributes(kind: "image", slot: "cover", state: "ready", edits: { "shown" => false }, uploader: stored_file.uploader, width: 64, height: 64)
    expect(sources).to eq([ recording_bytes("tagged.mp3") ])
    expect(StoredFile::Cleaning).to have_received(:clean_image).once
  end

  it "stores the cover sealed, holding the picture's bytes nowhere in storage, and deletes the temporary file" do
    made = []
    pictures = []
    allow(Tempfile).to receive(:new).and_wrap_original { |original, *args, **options| original.call(*args, **options).tap { made << it if Array(args.first).first == "picture" } }
    allow(StoredFile::Original).to receive(:encrypt_file).and_wrap_original do |original, path, **options|
      pictures << File.binread(path) if File.basename(path).start_with?("picture")
      original.call(path, **options)
    end

    with_own_storage do |root|
      stored_file, revision = processing_recording("tagged.mp3")
      stored_file.process(revision)
      cover = cover_of(stored_file.reload)

      expect(cover).to be_upload_sealed
      expect(cover.opened_upload.read).to eq(pictures.sole)
      expect(files_holding(pictures.sole, root)).to be_empty
    end
    expect(made.sole.path).to be_nil
  end

  it "makes no cover for a recording with no attached picture" do
    stored_file, revision = processing_recording("tagged.m4a")
    sources = picture_sources

    stored_file.process(revision)

    expect(stored_file.reload.children).to be_empty
    expect(sources).to be_empty
  end

  it "takes no frame of a moving picture an M4A carries as its cover, only a picture flagged attached" do
    moving = Dir.mktmpdir("moving") do |directory|
      system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc2=s=64x36:r=10:d=1", "-f", "lavfi", "-i", "sine=duration=1", "-map", "0", "-map", "1", "-c:v", "libx264",
             "-pix_fmt", "yuv420p", "-c:a", "aac", "-f", "mp4", "-brand", "M4A ", File.join(directory, "moving.m4a"), exception: true)
      File.binread(File.join(directory, "moving.m4a"))
    end
    stored_file, revision = processing_upload(moving, declared: "audio/mp4", kind: "audio")

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "ready", children: [])
  end

  it "leaves the recording ready without a cover when its picture cannot be made, reporting why and keeping no blob" do
    stored_file, revision = processing_recording("tagged.mp3")
    failure = StoredFile::Cleaning::Refused.new(:not_allowed)
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original { |original, source, output, args| args.include?("image2") ? raise(failure) : original.call(source, output, args) }
    allow(Rails.error).to receive(:report).and_call_original

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "ready", children: [])
    expect(ActiveStorage::Blob.where.missing(:attachments)).to be_empty
    expect(Rails.error).to have_received(:report).with(failure, hash_including(handled: true))
  end

  it "keeps the owner's choice to show the cover when the recording is cleaned again, and releases the old cover once the new one is ready" do
    stored_file, revision = processing_recording("tagged.mp3")
    perform_enqueued_jobs(only: StoredFile::ProcessJob) { stored_file.process(revision) }
    old_cover = cover_of(stored_file.reload)
    old_cover.update!(edits: { "shown" => true })

    perform_enqueued_jobs(only: StoredFile::ProcessJob) { stored_file.reprocess!(by: stored_file.uploader) }

    expect(StoredFile.exists?(old_cover.id)).to be(false)
    expect(stored_file.reload.children.where(slot: "cover")).to contain_exactly(have_attributes(state: "ready", edits: { "shown" => true }))
  end

  it "uploads the cleaned file from its path, as the same bytes, and leaves no temporary file behind" do
    seen = watching_cleaned
    stored_file, revision = processing_recording("tagged.m4a")

    stored_file.process(revision)

    aggregate_failures do
      expect(stored_file.reload.file.blob.checksum).to eq(seen.fetch(:checksum))
      expect(File.exist?(seen.fetch(:path))).to be(false)
    end
  end

  it "leaves no temporary file behind when the cleaned file is refused for its size" do
    seen = watching_cleaned
    workspace = create(:workspace, file_limits: { "audio" => { "size" => recording_bytes("tagged.m4a").bytesize } })
    stored_file, revision = processing_recording("tagged.m4a", workspace:)

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "too_large")
    expect(File.exist?(seen.fetch(:path))).to be(false)
  end

  it "leaves no temporary file behind when storing the cleaned file fails" do
    seen = watching_cleaned
    stored_file, revision = processing_recording("tagged.m4a")
    allow(ActiveStorage::Blob).to receive(:create_and_upload!).and_raise(IOError, "storage went away")

    expect { stored_file.process(revision) }.to raise_error(IOError)

    expect(File.exist?(seen.fetch(:path))).to be(false)
  end

  it "leaves no temporary file behind when the job is to be retried" do
    seen = watching_cleaned
    stored_file, revision = processing_recording("tagged.m4a")
    allow(ActiveStorage::Blob).to receive(:create_and_upload!).and_raise(HotCell::TransientFailure, "cell restarting")

    expect { stored_file.process(revision) }.to raise_error(HotCell::TransientFailure)

    expect(File.exist?(seen.fetch(:path))).to be(false)
  end

  describe "#opened_original" do
    it "opens the sealed original into a temporary file and answers its bytes" do
      stored_file = ready_stored_file(workspace: create(:workspace))

      opened = stored_file.opened_original

      expect(opened.read).to eq(fixture_bytes("gps.jpg"))
    ensure
      opened&.close!
    end

    it "is unreadable when no original is attached" do
      stored_file = ready_stored_file(workspace: create(:workspace))
      stored_file.original.purge

      expect { stored_file.reload.opened_original }.to raise_error(StoredFile::Original::Unreadable, /no original/)
    end

    it "is unreadable when the stored bytes no longer match their checksum" do
      stored_file = ready_stored_file(workspace: create(:workspace))
      stored = ActiveStorage::Blob.service.path_for(stored_file.original.key)
      File.binwrite(stored, File.binread(stored).reverse)

      expect { stored_file.opened_original }.to raise_error(StoredFile::Original::Unreadable, /changed in storage/)
    end

    it "is closed after a copy has read it" do
      source = ready_stored_file(workspace: create(:workspace))
      copy = create(:stored_file, state: "processing", copied_from: source, workspace: source.workspace, uploader: source.uploader, kind: source.kind)
      opened = nil
      allow(StoredFile::Original).to receive(:decrypt_file).and_wrap_original { |original, *args, **options| original.call(*args, **options).tap { opened = it } }

      copy.process(copy.revision)

      expect(copy.reload.state).to eq("ready")
      expect(opened).to be_closed
    end
  end

  it "leaves no temporary file behind when a later edit wins the row" do
    stored_file, revision = processing_recording("tagged.m4a")
    seen = watching_cleaned { stored_file.bump_revision! }

    stored_file.process(revision)

    expect(stored_file.reload.state).to eq("processing")
    expect(File.exist?(seen.fetch(:path))).to be(false)
  end

  it "seals the recording's original as it was uploaded" do
    stored_file, revision = processing_recording("tagged.m4a")

    stored_file.process(revision)

    stored_file.reload
    expect(stored_file.original.filename.to_s).to eq("original")
    expect(StoredFile::Original.decrypt(stored_file.original.download, stored_file_id: stored_file.id)).to eq(recording_bytes("tagged.m4a"))
    expect(stored_file.original_content_type).to eq("audio/mp4")
  end

  it "keeps the cleaned recording's length, which is no detail its owner hides or shows" do
    stored_file, revision = processing_recording("tagged.m4a")

    stored_file.process(revision)

    stored_file.reload
    expect(stored_file.details["duration"]).to be_within(0.1).of(3.0)
    expect(StoredFile::Details::FIELDS).not_to include("duration")
    expect(stored_file.shown_details).to be_empty
  end

  it "keeps the length of the sound that was cleaned, not the length the upload's header claims" do
    stored_file, revision = processing_recording("fake_length.m4a")

    stored_file.process(revision)

    expect(stored_file.reload.details["duration"]).to be_within(0.1).of(6.0)
  end

  it "keeps the recording's own title, artist and comment as details, hidden until its owner shows them" do
    stored_file, revision = processing_recording("tagged.m4a")

    stored_file.process(revision)

    stored_file.reload
    expect(stored_file.details).to include("title" => "Planted_title", "author" => "Planted_artist", "description" => "Planted_comment")
    expect(stored_file.shown_details_hash).to be_empty
  end

  # The upload's first probe, for its details, with tags added to its format; the cleaner's probes come after it.
  def probing_upload_with(format: {}, streams: [])
    probes = 0
    allow(StoredFile::MediaTools).to receive(:probe).and_wrap_original do |original, path|
      original.call(path).tap do |report|
        next unless (probes += 1) == 1

        [ report["format"], *report["streams"] ].zip([ format, *streams ]).each { |part, added| part["tags"] = part.fetch("tags", {}).merge(added.to_h) }
      end
    end
  end

  it "keeps a recording's album, and its date as the day it was taken" do
    probing_upload_with(format: { "ALBUM" => "Planted_album", "date" => "2024-05-01" })
    stored_file, revision = processing_recording("plain.wav")

    stored_file.process(revision)

    expect(stored_file.reload.details).to include("album" => "Planted_album", "taken_at" => "2024-05-01")
  end

  it "lets the recording's owner show its album" do
    probing_upload_with(format: { "album" => "Planted_album" })
    stored_file, revision = processing_recording("plain.wav")
    stored_file.process(revision)

    stored_file.reload.show_detail!("album", by: stored_file.uploader)

    expect(stored_file.reload.shown_details_hash).to eq("album" => "Planted_album")
  end

  it "keeps no date a calendar lacks, nor a tag that is not text" do
    probing_upload_with(format: { "date" => "2024-02-30", "album" => { "nested" => "Planted" } })
    stored_file, revision = processing_recording("plain.wav")

    stored_file.process(revision)

    expect(stored_file.reload.details.keys).not_to include("taken_at", "album")
  end

  it "takes a tag from the default audio stream only where the format lacks it" do
    probing_upload_with(format: { "title" => "Format_title" }, streams: [ { "title" => "First_title", "album" => "First_album" }, { "title" => "Default_title", "album" => "Default_album" } ])
    stored_file, revision = processing_recording("two_tracks.m4a")

    stored_file.process(revision)

    expect(stored_file.reload.details).to include("title" => "Format_title", "album" => "Default_album")
  end

  it "reads nothing, and raises nothing, from a probe report of any other shape" do
    reports = [ [], "report", { "format" => "x", "streams" => [ 1 ] }, { "format" => { "tags" => [ "title" ] }, "streams" => "x" } ]

    read = reports.map { StoredFile::Details.from_probe(it) }

    expect(read).to all(eq({}))
  end

  it "caps a recording's tag at the details' text limit and turns its control characters into spaces" do
    probing_upload_with(format: { "title" => "a" * 10_000, "comment" => "Planted\u0007comment" })
    stored_file, revision = processing_recording("plain.wav")

    stored_file.process(revision)

    stored_file.reload
    expect(stored_file.details["title"].length).to eq(StoredFile::Details::TEXT_LIMIT)
    expect(stored_file.details["description"]).to eq("Planted comment")
  end

  it "drops every invisible format character and line separator from a recording's tag, and keeps the right-to-left marks" do
    probing_upload_with(format: { "comment" => "A\u200Bb\uFEFFc\u{E0041}d\u2028e\u2029f\u202Eg\u200Fh" })
    stored_file, revision = processing_recording("plain.wav")

    stored_file.process(revision)

    expect(stored_file.reload.details["description"]).to eq("Abcd e f g\u200Fh")
  end

  it "keeps the zero-width non-joiner a Persian title needs" do
    persian = "\u0645\u06CC\u200C\u062E\u0648\u0627\u0647\u0645"
    probing_upload_with(format: { "title" => persian })
    stored_file, revision = processing_recording("plain.wav")

    stored_file.process(revision)

    expect(stored_file.reload.details["title"]).to eq(persian)
  end

  it "keeps the zero-width joiners an emoji family needs" do
    family = "\u{1F468}\u200D\u{1F469}\u200D\u{1F467}"
    probing_upload_with(format: { "album" => family })
    stored_file, revision = processing_recording("plain.wav")

    stored_file.process(revision)

    expect(stored_file.reload.details["album"]).to eq(family)
  end

  it "never probes bytes that are not a recording, though declared as one" do
    stored_file, revision = processing_upload(fixture_bytes("gps.jpg"), declared: "audio/mp4", kind: "audio")
    allow(StoredFile::MediaTools).to receive(:probe).and_call_original

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "not_allowed")
    expect(StoredFile::MediaTools).not_to have_received(:probe)
  end

  it "still reads an image's details only once it is cleaned, so an image the cleaner refuses is never read" do
    stored_file, revision = processing_upload(workspace: create(:workspace, file_limits: { "image" => { "pixels" => 1 } }))
    allow(StoredFile::Details).to receive(:extract).and_call_original

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "too_many_pixels")
    expect(StoredFile::Details).not_to have_received(:extract)
  end

  it "refuses a recording longer than its workspace's length, and keeps nothing of its upload" do
    stored_file, revision = processing_recording("long.m4a", workspace: create(:workspace, file_limits: { "audio" => { "seconds" => 10 } }))

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "too_long")
    expect(stored_file.upload.attached?).to be(false)
  end

  it "holds the cleaned recording to the size limit its upload was held to" do
    workspace = create(:workspace, file_limits: { "audio" => { "size" => recording_bytes("tagged.m4a").bytesize } })
    stored_file, revision = processing_recording("tagged.m4a", workspace:)

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "too_large")
  end

  it "refuses a recording in a workspace that turned audio off" do
    stored_file, revision = processing_recording("tagged.m4a", workspace: create(:workspace, file_limits: { "audio" => { "enabled" => false } }))

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "file_type_turned_off")
  end
end
