require "rails_helper"

# A recording's way from upload to ready, through the real ffmpeg the audio fixtures are made with.
RSpec.describe StoredFile, "processing a recording", skip: (%w[ffmpeg ffprobe exiftool].all? { |tool| ENV.fetch("PATH").split(File::PATH_SEPARATOR).any? { File.executable?(File.join(it, tool)) } } ? false : "ffmpeg, ffprobe and exiftool must be on the PATH") do
  include StoredFileFixtures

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

  it "still refuses a video, which has no cleaner yet, before any cleaner reads it" do
    stored_file, revision = processing_upload(recording_bytes("tagged.m4a"), declared: "video/mp4", kind: "video")
    allow(StoredFile::Cleaning).to receive(:clean_image).and_call_original
    allow(StoredFile::AudioCleaning).to receive(:clean).and_call_original

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "not_allowed")
    expect(StoredFile::Cleaning).not_to have_received(:clean_image)
    expect(StoredFile::AudioCleaning).not_to have_received(:clean)
  end
end
