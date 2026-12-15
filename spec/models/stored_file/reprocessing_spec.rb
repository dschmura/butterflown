require "rails_helper"

# A ready or failed file cleaned again from its own sealed original, through the real ffmpeg the video fixtures are made with.
RSpec.describe StoredFile, "reprocessing", media_tools: %w[ffmpeg ffprobe exiftool perl] do
  include StoredFileFixtures
  include ActiveJob::TestHelper

  before(:context) do
    @made_videos = Dir.mktmpdir("videos")
    system("sh", Rails.root.join("spec/fixtures/files/stored_files/video/make.sh").to_s, @made_videos, out: File::NULL, exception: true)
  end

  after(:context) { FileUtils.remove_entry(@made_videos) }

  def ready_video(name = "phone.mov", **attributes)
    stored_file, revision = processing_upload(File.binread(File.join(@made_videos, name)), declared: "video/mp4", kind: "video", workspace: create(:workspace), **attributes)
    perform_enqueued_jobs(only: StoredFile::ProcessJob) { stored_file.process(revision) }
    stored_file.reload
  end

  it "moves a ready video to processing under a new revision, enqueues its job at that revision, and makes it ready again from its original" do
    switch_video_on
    stored_file = ready_video
    revision = stored_file.revision
    original = stored_file.original.blob
    allow(StoredFile::VideoCleaning).to receive(:clean).and_call_original

    stored_file.reprocess!(by: stored_file.uploader)

    expect(stored_file.reload).to have_attributes(state: "processing", revision: revision + 1)
    expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, revision + 1)
    perform_enqueued_jobs(only: StoredFile::ProcessJob)
    expect(stored_file.reload).to have_attributes(state: "ready", failure: nil, width: 64, height: 96)
    expect(stored_file.original.blob).to eq(original)
    expect(StoredFile::VideoCleaning).to have_received(:clean).once
    expect(stored_file.opened_original.read).to eq(File.binread(File.join(@made_videos, "phone.mov")))
  end

  it "writes nothing from a job still at the revision before the reprocess" do
    switch_video_on
    stored_file = ready_video
    stale = stored_file.revision
    file = stored_file.file.blob

    stored_file.reprocess!(by: stored_file.uploader)
    stored_file.process(stale)

    expect(stored_file.reload).to have_attributes(state: "processing", revision: stale + 1, processing_started_at: nil)
    expect(stored_file.file.blob).to eq(file)
  end

  it "leaves a refused reprocess failed with its reason and its original kept, and cleans it again from there" do
    stored_file = ready_stored_file(uploader: create(:user))
    original = stored_file.original.blob
    allow(StoredFile::Cleaning).to receive(:clean_image).and_raise(StoredFile::Cleaning::Refused.new(:not_cleaned))
    stored_file.reprocess!(by: stored_file.uploader)

    perform_enqueued_jobs(only: StoredFile::ProcessJob)

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "not_cleaned")
    expect(stored_file.original.blob).to eq(original)
    allow(StoredFile::Cleaning).to receive(:clean_image).and_call_original
    stored_file.reprocess!(by: stored_file.uploader)
    perform_enqueued_jobs(only: StoredFile::ProcessJob)
    expect(stored_file.reload).to have_attributes(state: "ready", failure: nil)
  end

  def reprocess_under_a_newer_key(stored_file)
    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_wrap_original { |held| [ *Array(held.call), "b" * 32 ] }
    perform_enqueued_jobs { stored_file.reprocess!(by: stored_file.uploader) }
    stored_file.reload
  end

  it "seals the original again under the newest key when it holds an older one, and purges the earlier blob" do
    stored_file = ready_stored_file(uploader: create(:user))
    earlier = stored_file.original.blob

    reprocess_under_a_newer_key(stored_file)

    expect(stored_file).to have_attributes(state: "ready", original_key_fingerprint: StoredFile::Original.fingerprints.last)
    expect(stored_file.original.blob).not_to eq(earlier)
    expect(earlier.service.exist?(earlier.key)).to be(false)
    expect(stored_file.opened_original.read).to eq(fixture_bytes("gps.jpg"))
  end

  it "keeps the original and the fingerprint of the key that seals it when a newer key's cleaning is refused" do
    stored_file = ready_stored_file(uploader: create(:user))
    original = stored_file.original.blob
    fingerprint = stored_file.original_key_fingerprint
    allow(StoredFile::Cleaning).to receive(:clean_image).and_raise(StoredFile::Cleaning::Refused.new(:not_cleaned))

    reprocess_under_a_newer_key(stored_file)

    expect(stored_file).to have_attributes(state: "failed", original_key_fingerprint: fingerprint)
    expect(stored_file.original.blob).to eq(original)
    expect(stored_file.opened_original.read).to eq(fixture_bytes("gps.jpg"))
  end

  it "refuses a video's reprocess while the user it counts against already has the limit waiting, moving nothing" do
    switch_video_on
    stored_file = ready_video
    StoredFile::VIDEOS_WAITING_LIMIT.times { create(:stored_file, kind: "video", state: "processing", uploader: stored_file.uploader) }

    expect { stored_file.reprocess!(by: stored_file.uploader) }
      .to raise_error(ActiveRecord::RecordInvalid) { expect(it.record.errors[:base]).to eq([ I18n.t("stored_files.videos_waiting", count: StoredFile::VIDEOS_WAITING_LIMIT) ]) }

    expect(stored_file.reload).to have_attributes(state: "ready", revision: stored_file.revision)
    expect(StoredFile::ProcessJob).not_to have_been_enqueued.with(stored_file, anything)
  end

  it "counts no other kind against the video cap" do
    stored_file = ready_stored_file(uploader: create(:user))
    StoredFile::VIDEOS_WAITING_LIMIT.times { create(:stored_file, kind: "video", state: "processing", uploader: stored_file.uploader) }

    stored_file.reprocess!(by: stored_file.uploader)

    expect(stored_file.reload.state).to eq("processing")
  end

  it "refuses a failed file that holds only a raw upload, moving nothing" do
    stored_file, = processing_upload
    stored_file.update!(state: "failed", failure: "not_cleaned")

    expect { stored_file.reprocess!(by: stored_file.uploader) }.to raise_error(StoredFile::Processing::NotReprocessable, /no original or sealed upload/)

    expect(stored_file.reload).to have_attributes(state: "failed", revision: stored_file.revision)
  end

  it "refuses a file being prepared whose upload is sealed, moving nothing" do
    stored_file = StoredFile.create_sealed!(StringIO.new(fixture_bytes("gps.jpg")), kind: "image", state: "processing", uploader: create(:user))

    expect { stored_file.reprocess!(by: stored_file.uploader) }.to raise_error(StoredFile::Processing::NotReprocessable, /not ready or failed/)

    expect(stored_file.reload).to have_attributes(state: "processing", revision: 0)
  end

  it "refuses a file being prepared, and one with no original, moving nothing" do
    processing, = processing_upload
    unsealed = create(:stored_file, state: "failed", failure: "not_cleaned")

    [ processing, unsealed ].each do |stored_file|
      expect { stored_file.reprocess!(by: stored_file.uploader) }.to raise_error(StoredFile::Processing::NotReprocessable)
    end

    expect([ processing.reload.revision, unsealed.reload.state ]).to eq([ processing.revision, "failed" ])
  end

  it "refuses a file another write moved on since it was read" do
    stored_file = ready_stored_file(uploader: create(:user))
    StoredFile.where(id: stored_file.id).update_all(state: "processing", revision: stored_file.revision + 1)

    expect { stored_file.reprocess!(by: stored_file.uploader) }.to raise_error(StoredFile::Processing::NotReprocessable)

    expect(stored_file.reload).to have_attributes(state: "processing", revision: stored_file.revision)
  end

  it "merges the edits it is given into the file's own, for the job to read" do
    stored_file = ready_stored_file(uploader: create(:user))
    stored_file.update!(edits: { "crop" => { "x" => 1 } })

    stored_file.reprocess!(by: stored_file.uploader, edits: { "poster_at" => 3 })

    expect(stored_file.reload.edits).to eq("crop" => { "x" => 1 }, "poster_at" => 3)
  end

  it "keeps an edit another copy of the file wrote after this one was read, changing only its own" do
    stored_file = ready_stored_file(uploader: create(:user))
    StoredFile.find(stored_file.id).update!(edits: { "poster_at" => 3 })

    stored_file.reprocess!(by: stored_file.uploader, edits: { "crop" => { "x" => 1 } })

    expect(stored_file.reload.edits).to eq("poster_at" => 3, "crop" => { "x" => 1 })
  end

  it "refuses a recording's reprocess while the media tools are unavailable, leaving it ready with no job" do
    switch_video_on
    stored_file = ready_video
    allow(StoredFile::MediaTools).to receive(:available?).and_return(false)

    expect { stored_file.reprocess!(by: stored_file.uploader) }
      .to raise_error(StoredFile::Processing::Unavailable) { expect(it.reason).to eq(:media_unavailable) }

    expect(stored_file.reload).to have_attributes(state: "ready", revision: stored_file.revision)
    expect(StoredFile::ProcessJob).not_to have_been_enqueued.with(stored_file, anything)
  end

  it "refuses a reprocess of a file type its workspace turned off since, leaving it ready with no job" do
    switch_video_on
    stored_file = ready_video
    stored_file.workspace.update!(file_limits: { "video" => { "enabled" => false } })

    expect { stored_file.reprocess!(by: stored_file.uploader) }
      .to raise_error(StoredFile::Processing::Unavailable) { expect(it.reason).to eq(:file_type_turned_off) }

    expect(stored_file.reload).to have_attributes(state: "ready", revision: stored_file.revision)
    expect(StoredFile::ProcessJob).not_to have_been_enqueued.with(stored_file, anything)
  end

  it "keeps the later of two posters when the earlier one is ready first" do
    switch_video_on
    stored_file = ready_video
    earlier, later = 2.times.map { processing_upload(fixture_bytes("alpha.png"), declared: "image/png", parent: stored_file, slot: "poster", uploader: stored_file.uploader).first }

    earlier.process(earlier.revision)
    later.process(later.revision)

    expect(stored_file.reload.children.where(slot: "poster")).to contain_exactly(later)
  end

  it "refuses anyone but the file's owner" do
    stored_file = ready_stored_file(uploader: create(:user))

    expect { stored_file.reprocess!(by: create(:user)) }.to raise_error(StoredFile::NotOwner)

    expect(stored_file.reload.state).to eq("ready")
  end

  it "releases the old poster once the new one is ready, and keeps it until then" do
    switch_video_on
    stored_file = ready_video
    old_poster = stored_file.poster

    perform_enqueued_jobs(only: StoredFile::ProcessJob) { stored_file.reprocess!(by: stored_file.uploader) }

    expect(StoredFile.exists?(old_poster.id)).to be(false)
    expect(stored_file.reload.children.where(slot: "poster")).to contain_exactly(have_attributes(state: "ready", kind: "image"))
  end

  it "keeps the old poster while the new one is still being cleaned" do
    switch_video_on
    stored_file = ready_video
    old_poster = stored_file.poster
    stored_file.reprocess!(by: stored_file.uploader)

    stored_file.process(stored_file.reload.revision)

    expect(stored_file.reload.children.where(slot: "poster").pluck(:id, :state)).to contain_exactly([ old_poster.id, "ready" ], [ be > old_poster.id, "processing" ])
  end

  def two_pictures
    Dir.mktmpdir("pictures") do |directory|
      system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc2=s=64x36:r=10:d=1", "-f", "lavfi", "-i", "testsrc2=s=32x18:r=10:d=1", "-map", "0", "-map", "1",
             "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", File.join(directory, "two.mp4"), exception: true)
      File.binread(File.join(directory, "two.mp4"))
    end
  end

  # The length of the cleaned file's sound stream alone, as ffprobe reads it.
  def sound_length(stored_file)
    stored_file.file.open { |file| Float(StoredFile::MediaCleaning.streams_of(StoredFile::MediaTools.probe(file.path), "audio").sole["duration"]) }
  end

  it "cleans a video again with the sound the owner picks, ready with that sound" do
    switch_video_on
    stored_file = ready_video("two_audio.mp4")
    allow(StoredFile::VideoCleaning).to receive(:clean).and_call_original

    perform_enqueued_jobs(only: StoredFile::ProcessJob) { stored_file.pick_track!("audio", 1, by: stored_file.uploader) }

    expect(stored_file.reload).to have_attributes(state: "ready", edits: { "audio_track" => 1 })
    expect(StoredFile::VideoCleaning).to have_received(:clean).with(anything, hash_including(audio_track: 1, video_track: nil))
    expect(sound_length(stored_file)).to be_within(0.2).of(1)
  end

  it "cleans a video again with the picture the owner picks" do
    switch_video_on
    stored_file, revision = processing_upload(two_pictures, declared: "video/mp4", kind: "video", workspace: create(:workspace))
    stored_file.process(revision)

    perform_enqueued_jobs(only: StoredFile::ProcessJob) { stored_file.reload.pick_track!("video", 1, by: stored_file.uploader) }

    expect(stored_file.reload).to have_attributes(state: "ready", width: 32, height: 18, edits: { "video_track" => 1 })
  end

  it "cleans a recording again with the track the owner picks" do
    stored_file = ready_stored_file(uploader: create(:user))
    stored_file.update!(kind: "audio", details: { "streams" => [ { "kind" => "audio", "track" => 0 }, { "kind" => "audio", "track" => 1 } ] })
    allow(StoredFile::AudioCleaning).to receive(:clean).and_raise(StoredFile::Cleaning::Refused.new(:not_cleaned))

    perform_enqueued_jobs(only: StoredFile::ProcessJob) { stored_file.pick_track!("audio", 0, by: stored_file.uploader) }

    expect(StoredFile::AudioCleaning).to have_received(:clean).with(anything, seconds: anything, track: 0)
  end

  it "refuses a track the stored list does not hold, a kind with none, and a number that is not a whole one, moving nothing" do
    stored_file = ready_stored_file(uploader: create(:user))
    stored_file.update!(kind: "audio", details: { "streams" => [ { "kind" => "audio", "track" => 0 }, { "kind" => "audio", "track" => 1 } ] })
    picks = [ [ "audio", 2 ], [ "audio", -1 ], [ "audio", "1" ], [ "audio", 1.0 ], [ "video", 0 ], [ "subtitle", 0 ] ]

    picks.each do |kind, track|
      expect { stored_file.pick_track!(kind, track, by: stored_file.uploader) }.to raise_error(StoredFile::Processing::NotAPick)
    end

    expect(stored_file.reload).to have_attributes(state: "ready", edits: {})
  end

  def two_track_recording(edits: {}, state: "ready")
    stored_file = ready_stored_file(uploader: create(:user))
    stored_file.update!(kind: "audio", state:, edits:, details: { "streams" => [ { "kind" => "audio", "track" => 0 }, { "kind" => "audio", "track" => 1 } ] })
    stored_file
  end

  it "clears a stored pick when the owner picks the track as uploaded, cleaning the file again" do
    stored_file = two_track_recording(edits: { "audio_track" => 1, "poster_at" => 2 })

    stored_file.pick_track!("audio", nil, by: stored_file.uploader)

    expect(stored_file.reload).to have_attributes(state: "processing", edits: { "poster_at" => 2 })
    expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision)
  end

  it "cleans nothing again when the pick is the track already stored" do
    stored_file = two_track_recording(edits: { "audio_track" => 1 })

    picked = stored_file.pick_track!("audio", 1, by: stored_file.uploader)

    expect([ picked, stored_file.reload.state ]).to eq([ false, "ready" ])
    expect(StoredFile::ProcessJob).not_to have_been_enqueued.with(stored_file, anything)
  end

  it "cleans nothing again when the owner picks the track as uploaded and no pick is stored" do
    stored_file = two_track_recording

    picked = stored_file.pick_track!("audio", nil, by: stored_file.uploader)

    expect([ picked, stored_file.reload.state ]).to eq([ false, "ready" ])
    expect(StoredFile::ProcessJob).not_to have_been_enqueued.with(stored_file, anything)
  end

  it "cleans a failed file again with the track already stored, so the owner can retry it" do
    stored_file = two_track_recording(edits: { "audio_track" => 1 }, state: "failed")

    picked = stored_file.pick_track!("audio", 1, by: stored_file.uploader)

    expect([ picked, stored_file.reload.state ]).to eq([ true, "processing" ])
  end

  it "lists a file's tracks of a kind from its stored streams" do
    stored_file = build(:stored_file, details: { "streams" => [ { "kind" => "video", "track" => 0 }, { "kind" => "audio", "track" => 0, "language" => "eng" } ] })

    expect([ stored_file.tracks("audio"), stored_file.tracks("video").size, build(:stored_file).tracks("audio") ]).to eq([ [ { "kind" => "audio", "track" => 0, "language" => "eng" } ], 1, [] ])
  end
end
