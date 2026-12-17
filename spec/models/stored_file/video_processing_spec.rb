require "rails_helper"

# A video's way from upload to ready, through the real ffmpeg the video fixtures are made with.
RSpec.describe StoredFile, "processing a video", media_tools: %w[ffmpeg ffprobe exiftool perl] do
  include StoredFileFixtures
  include ActiveJob::TestHelper

  before(:context) do
    @made_videos = Dir.mktmpdir("videos")
    system("sh", Rails.root.join("spec/fixtures/files/stored_files/video/make.sh").to_s, @made_videos, out: File::NULL, exception: true)
  end

  after(:context) { FileUtils.remove_entry(@made_videos) }

  def video_bytes(name) = File.binread(File.join(@made_videos, name))

  def processing_video(name, **attributes)
    processing_upload(video_bytes(name), kind: "video", **attributes)
  end

  def turn_video_on
    allow(StoredFiles.config.video).to receive(:[]).and_call_original
    allow(StoredFiles.config.video).to receive(:[]).with(:enabled).and_return(true)
  end

  it "refuses a video as file_type_turned_off while the app has video off, reading none of its bytes" do
    workspaced, workspaced_revision = processing_video("phone.mov", workspace: create(:workspace))
    alone, alone_revision = processing_video("phone.mov")
    allow(ActiveStorage::Blob.service).to receive(:download).and_call_original
    allow(StoredFile::VideoCleaning).to receive(:clean)

    workspaced.process(workspaced_revision)
    alone.process(alone_revision)

    expect([ workspaced.reload, alone.reload ].map { it.values_at(:state, :failure) }).to all(eq(%w[failed file_type_turned_off]))
    expect(ActiveStorage::Blob.service).not_to have_received(:download)
    expect(StoredFile::VideoCleaning).not_to have_received(:clean)
  end

  it "makes a waiting video ready as file.mp4, upright, with its tags read before cleaning and hidden" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))

    stored_file.process(revision)

    stored_file.reload
    aggregate_failures do
      expect(stored_file).to have_attributes(state: "ready", width: 64, height: 96, shown_details: [])
      expect(stored_file.file.blob).to have_attributes(filename: ActiveStorage::Filename.new("file.mp4"), content_type: "video/mp4")
      expect(stored_file.file.blob.variant_records).to be_empty
      expect(stored_file.details).to include("title" => "Planted_title", "description" => "Planted_comment", "gps_latitude" => 12.3456, "gps_longitude" => -45.6789)
      expect(stored_file.upload).not_to be_attached
    end
  end

  it "reads a video's tags from the upload before cleaning it, and only once its bytes sniff as video" do
    turn_video_on
    video, video_revision = processing_video("phone.mov", workspace: create(:workspace))
    sound, sound_revision = processing_video("sound.m4a", workspace: create(:workspace))
    order = []
    allow(StoredFile::Details).to receive(:from_probe).and_wrap_original { |original, *args| order << :details and original.call(*args) }
    allow(StoredFile::VideoCleaning).to receive(:clean).and_wrap_original { |original, *args, **options| order << :clean and original.call(*args, **options) }
    probed = []
    allow(StoredFile::MediaTools).to receive(:probe).and_wrap_original { |original, path| probed << File.binread(path) and original.call(path) }

    video.process(video_revision)
    sound.process(sound_revision)

    expect(order).to eq(%i[details clean clean])
    expect(sound.reload.failure).to eq("not_allowed")
    expect(probed).to include(video_bytes("phone.mov")).and(satisfy { !it.include?(video_bytes("sound.m4a")) })
  end

  # ffmpeg writes no picture subtitles from text, so those are an SRT track renamed to the codec a DVD's or a Blu-ray's has.
  def video_with_subtitles(codec, renamed: nil)
    Dir.mktmpdir("subtitled") do |directory|
      File.write(File.join(directory, "words.srt"), "1\n00:00:00,000 --> 00:00:01,000\nPlanted subtitle\n")
      system("ffmpeg", "-v", "error", "-i", File.join(@made_videos, "plain.mkv"), "-i", File.join(directory, "words.srt"), "-map", "0", "-map", "1",
             "-c", "copy", "-c:s", codec, File.join(directory, "made.mkv"), exception: true)
      bytes = File.binread(File.join(directory, "made.mkv"))
      renamed ? bytes.sub("S_TEXT/UTF8".b, renamed.ljust(11, "\0").b) : bytes
    end
  end

  it "makes a video ready whatever subtitles came inside it, and keeps none of them in the cleaned file" do
    turn_video_on
    uploads = [ video_with_subtitles("ass"), video_with_subtitles("srt", renamed: "S_VOBSUB"), video_with_subtitles("srt", renamed: "S_HDMV/PGS") ]

    videos = uploads.map do |bytes|
      stored_file, revision = processing_upload(bytes, kind: "video", workspace: create(:workspace))
      stored_file.process(revision)
      stored_file.reload
    end

    expect(videos.map { [ it.state, it.failure ] }).to all(eq([ "ready", nil ]))
    streams = videos.map { |video| video.file.open { StoredFile::MediaTools.probe(it.path)["streams"].pluck("codec_type") } }
    expect(streams).to all(contain_exactly("video", "audio"))
  end

  it "keeps a video's chapters as details, read from the upload, though cleaning drops them from the file" do
    turn_video_on
    chaptered = Dir.mktmpdir("chapters") do |directory|
      File.write(File.join(directory, "chapters.txt"), ";FFMETADATA1\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=1000\ntitle=Opening\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=1000\nEND=2000\ntitle=Closing\n")
      system("ffmpeg", "-v", "error", "-i", File.join(@made_videos, "two_audio.mp4"), "-i", File.join(directory, "chapters.txt"), "-map", "0:v", "-map", "0:a:0",
             "-map_chapters", "1", "-c", "copy", File.join(directory, "chaptered.mp4"), exception: true)
      File.binread(File.join(directory, "chaptered.mp4"))
    end
    stored_file, revision = processing_upload(chaptered, kind: "video", workspace: create(:workspace))

    stored_file.process(revision)

    stored_file.reload
    expect(stored_file.details["chapters"]).to eq([ { "start" => 0.0, "title" => "Opening" }, { "start" => 1.0, "title" => "Closing" } ])
    expect(stored_file.shown_details).to be_empty
  end

  # Two sounds, each with a planted title, one with a language code and one with a language name.
  def titled_tracks
    Dir.mktmpdir("tracks") do |directory|
      system("ffmpeg", "-v", "error", "-i", File.join(@made_videos, "two_audio.mp4"), "-map", "0", "-c", "copy", "-metadata:s:a:0", "language=eng", "-metadata:s:a:0", "title=Planted_track",
             "-metadata:s:a:1", "language=English", "-metadata:s:a:1", "title=Planted_second", File.join(directory, "titled.mkv"), exception: true)
      File.binread(File.join(directory, "titled.mkv"))
    end
  end

  it "keeps the streams it cleaned from, by kind, ordinal, language code and channels, and never a stream's title" do
    turn_video_on
    stored_file, revision = processing_upload(titled_tracks, kind: "video", workspace: create(:workspace))

    stored_file.process(revision)

    stored_file.reload
    expect(stored_file.details["streams"]).to eq([ { "kind" => "video", "track" => 0 }, { "kind" => "audio", "track" => 0, "language" => "eng", "channels" => 1 },
                                                  { "kind" => "audio", "track" => 1, "channels" => 1 } ])
    expect(stored_file.details["streams"].to_json).not_to include("Planted")
  end

  it "reads the streams again from the original when it is cleaned again" do
    turn_video_on
    stored_file, revision = processing_upload(titled_tracks, kind: "video", workspace: create(:workspace))
    stored_file.process(revision)
    stored_file.reload.update!(details: stored_file.details.merge("streams" => []))

    stored_file.reprocess!(by: stored_file.uploader)
    stored_file.process(stored_file.reload.revision)

    expect(stored_file.reload.details["streams"].map { it.values_at("kind", "track") }).to eq([ [ "video", 0 ], [ "audio", 0 ], [ "audio", 1 ] ])
  end

  # Each poster frame's seek, and the name of the file it was taken from, as processing asks ffmpeg for them.
  def poster_seeks
    seeks = []
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original do |original, source, output, args, **options|
      seeks << [ File.basename(source)[/\A[a-z]+/], options[:seek]&.to_s ] if args.include?("image2")
      original.call(source, output, args, **options)
    end
    seeks
  end

  # The flags each poster frame was asked for; the seek is never one of them.
  def poster_flags
    flags = []
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original do |original, source, output, args, **options|
      flags << args if args.include?("image2")
      original.call(source, output, args, **options)
    end
    flags
  end

  it "makes a poster from the cleaned video's frame a second in, a child image cleaned through the image path" do
    turn_video_on
    holder = TestHolder.create!(workspace: create(:workspace))
    stored_file, revision = processing_video("phone.mov", workspace: holder.workspace, holder:, slot: "recording")
    seeks = poster_seeks
    allow(StoredFile::Cleaning).to receive(:clean_image).and_call_original

    perform_enqueued_jobs(only: StoredFile::ProcessJob) { stored_file.process(revision) }

    poster = stored_file.reload.poster
    expect(seeks).to eq([ %w[cleaned 1] ])
    expect(poster).to have_attributes(kind: "image", slot: "poster", state: "ready", holder:, workspace: holder.workspace, uploader: stored_file.uploader, width: 64, height: 96)
    expect(poster.file.blob.variant_records).not_to be_empty
    expect(StoredFile::Cleaning).to have_received(:clean_image).once
  end

  # The bytes of each file a poster frame was taken from.
  def poster_sources
    sources = []
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original do |original, source, output, args, **options|
      sources << File.binread(source) if args.include?("image2")
      original.call(source, output, args, **options)
    end
    sources
  end

  def ready_video(name = "phone.mov")
    stored_file, revision = processing_video(name, workspace: create(:workspace))
    perform_enqueued_jobs(only: StoredFile::ProcessJob) { stored_file.process(revision) }
    stored_file.reload
  end

  it "asks for a poster's seek as its own option, never as a flag among the arguments" do
    turn_video_on
    flags = poster_flags
    stored_file = ready_video

    expect(flags).to be_present
    expect(flags).to all(satisfy { |args| args.exclude?("-ss") })
    expect(stored_file.poster).to be_present
  end

  it "remakes only the poster, at the second its owner picks, from the cleaned file, on the video queue, leaving the video's revision" do
    turn_video_on
    stored_file = ready_video
    old_poster = stored_file.poster
    revision = stored_file.revision
    seeks = poster_seeks

    stored_file.pick_poster_frame!(1, by: stored_file.uploader)

    expect(StoredFile::PosterJob).to have_been_enqueued.on_queue("stored_files_video").with(stored_file)
    perform_enqueued_jobs(only: StoredFile::PosterJob)
    perform_enqueued_jobs(only: StoredFile::ProcessJob)
    expect(stored_file.reload).to have_attributes(state: "ready", revision:, edits: include("poster_at" => 1))
    expect(seeks).to eq([ [ nil, "1" ] ])
    expect(stored_file.children.where(slot: "poster")).to contain_exactly(have_attributes(state: "ready").and(satisfy { it.id > old_poster.id }))
  end

  it "takes a picked frame from the cleaned file, never the original" do
    turn_video_on
    stored_file = ready_video
    sources = poster_sources

    stored_file.pick_poster_frame!(0, by: stored_file.uploader)
    perform_enqueued_jobs(only: StoredFile::PosterJob)

    expect(sources).to eq([ stored_file.file.download ])
  end

  it "clamps a picked second to the recording's length" do
    turn_video_on
    stored_file = ready_video

    picked = [ 99, -5 ].map { stored_file.pick_poster_frame!(it, by: stored_file.uploader) && stored_file.reload.edits["poster_at"] }

    expect(picked).to eq([ 2, 0 ])
  end

  it "takes the picture's last whole second for a pick at its end" do
    turn_video_on
    stored_file = ready_video
    seeks = poster_seeks

    stored_file.pick_poster_frame!(2, by: stored_file.uploader)
    perform_enqueued_jobs(only: StoredFile::PosterJob)

    expect(seeks).to eq([ [ nil, "1" ] ])
  end

  it "refuses a second that is not a whole number, anyone but the owner, and a video not ready, writing nothing" do
    turn_video_on
    stored_file = ready_video
    preparing = create(:stored_file, kind: "video", state: "processing")

    expect { stored_file.pick_poster_frame!("1", by: stored_file.uploader) }.to raise_error(StoredFile::Processing::NotAPick)
    expect { stored_file.pick_poster_frame!(1.5, by: stored_file.uploader) }.to raise_error(StoredFile::Processing::NotAPick)
    expect { stored_file.pick_poster_frame!(1, by: create(:user)) }.to raise_error(StoredFile::NotOwner)
    expect { preparing.pick_poster_frame!(1, by: preparing.uploader) }.to raise_error(StoredFile::Processing::NotAPick)

    expect([ stored_file.reload.edits, preparing.reload.edits ]).to eq([ {}, {} ])
    expect(StoredFile::PosterJob).not_to have_been_enqueued
  end

  it "enqueues one frame job for two quick picks, and that job takes the later second" do
    turn_video_on
    stored_file = ready_video
    seeks = poster_seeks

    2.times { stored_file.pick_poster_frame!(it, by: stored_file.uploader) }

    expect(StoredFile::PosterJob).to have_been_enqueued.once
    perform_enqueued_jobs(only: StoredFile::PosterJob)
    expect(seeks).to eq([ [ nil, "1" ] ])
  end

  it "enqueues another frame job for a pick made once the waiting one has started" do
    turn_video_on
    stored_file = ready_video
    stored_file.pick_poster_frame!(0, by: stored_file.uploader)
    perform_enqueued_jobs(only: StoredFile::PosterJob)

    stored_file.pick_poster_frame!(1, by: stored_file.uploader)

    expect(StoredFile::PosterJob).to have_been_enqueued.with(stored_file)
  end

  it "enqueues another frame job when the waiting one has waited past the stuck time" do
    turn_video_on
    stored_file = ready_video
    stored_file.pick_poster_frame!(0, by: stored_file.uploader)
    clear_enqueued_jobs

    travel(StoredFile::STUCK_AFTER + 1.minute) { stored_file.pick_poster_frame!(1, by: stored_file.uploader) }

    expect(StoredFile::PosterJob).to have_been_enqueued.with(stored_file)
  end

  def waiting_posters(video) = video.children.where(slot: "poster", state: "processing")

  it "keeps a poster uploaded after a frame pick, though the frame's job runs and is ready last" do
    turn_video_on
    video = ready_video
    video.pick_poster_frame!(1, by: video.uploader)
    uploaded = video.replace_poster!(upload: StringIO.new(fixture_bytes("alpha.png")), uploader: video.uploader)
    uploaded.process(uploaded.revision)
    perform_enqueued_jobs(only: StoredFile::PosterJob)
    framed = waiting_posters(video).sole

    framed.process(framed.revision)

    expect(video.children.where(slot: "poster")).to contain_exactly(uploaded)
  end

  it "keeps a frame picked after an upload, though the upload is ready last" do
    turn_video_on
    video = ready_video
    uploaded = video.replace_poster!(upload: StringIO.new(fixture_bytes("alpha.png")), uploader: video.uploader)
    video.pick_poster_frame!(1, by: video.uploader)
    perform_enqueued_jobs(only: StoredFile::PosterJob)
    framed = waiting_posters(video).where.not(id: uploaded.id).sole

    framed.process(framed.revision)
    uploaded.process(uploaded.revision)

    expect(video.children.where(slot: "poster")).to contain_exactly(framed)
  end

  it "keeps a frame pick written by another copy of the video, writing only its own key" do
    turn_video_on
    stored_file = ready_video
    other_copy = StoredFile.find(stored_file.id)
    other_copy.update!(edits: other_copy.edits.merge("audio_track" => 0))

    stored_file.pick_poster_frame!(1, by: stored_file.uploader)

    expect(stored_file.reload.edits).to include("audio_track" => 0, "poster_at" => 1)
  end

  it "keeps a frame pick when a track pick from another copy of the video follows it" do
    turn_video_on
    stored_file = ready_video
    other_copy = StoredFile.find(stored_file.id)
    stored_file.pick_poster_frame!(1, by: stored_file.uploader)

    other_copy.reprocess!(by: other_copy.uploader, edits: { "audio_track" => 0 })

    expect(stored_file.reload.edits).to include("audio_track" => 0, "poster_at" => 1)
  end

  it "refuses a frame pick while the media tools are unavailable, enqueueing nothing" do
    turn_video_on
    stored_file = ready_video
    allow(StoredFile::MediaTools).to receive(:available?).and_return(false)

    expect { stored_file.pick_poster_frame!(1, by: stored_file.uploader) }
      .to raise_error(StoredFile::Processing::Unavailable) { expect(it.reason).to eq(:media_unavailable) }

    expect(stored_file.reload.edits).not_to include("poster_at")
    expect(StoredFile::PosterJob).not_to have_been_enqueued
  end

  it "refuses a frame pick on a video its workspace turned off since, enqueueing nothing" do
    turn_video_on
    stored_file = ready_video
    stored_file.workspace.update!(file_limits: { "video" => { "enabled" => false } })

    expect { stored_file.pick_poster_frame!(1, by: stored_file.uploader) }
      .to raise_error(StoredFile::Processing::Unavailable) { expect(it.reason).to eq(:file_type_turned_off) }

    expect(StoredFile::PosterJob).not_to have_been_enqueued
  end

  it "makes no poster for a video that is no longer ready when the job runs" do
    turn_video_on
    stored_file = ready_video
    stored_file.pick_poster_frame!(1, by: stored_file.uploader)
    StoredFile.where(id: stored_file.id).update_all(state: "processing")

    perform_enqueued_jobs(only: StoredFile::PosterJob)

    expect(stored_file.reload.children.where(slot: "poster").count).to eq(1)
  end

  it "takes the picked second when the video is cleaned again" do
    turn_video_on
    stored_file = ready_video
    stored_file.update!(edits: { "poster_at" => 0 })
    seeks = poster_seeks

    stored_file.reprocess!(by: stored_file.uploader)
    stored_file.process(stored_file.reload.revision)

    expect(seeks).to eq([ %w[cleaned 0] ])
  end

  it "keeps an uploaded image as a video's new poster child, its type by its bytes, for the image path" do
    video = create(:stored_file, kind: "video", state: "ready", workspace: create(:workspace))
    uploader = create(:user)

    poster = video.replace_poster!(upload: StringIO.new(fixture_bytes("alpha.png")), uploader:)

    expect(poster).to have_attributes(parent: video, kind: "image", slot: "poster", state: "processing", uploader:, workspace: video.workspace)
    expect(poster.reload).to be_upload_sealed
    expect(poster.opened_upload.read).to eq(fixture_bytes("alpha.png"))
    expect(StoredFile::ProcessJob).to have_been_enqueued.with(poster, poster.revision)
  end

  it "stores an uploaded poster sealed, and no file in storage holds its bytes" do
    video = create(:stored_file, kind: "video", state: "ready")

    with_own_storage do |root|
      video.replace_poster!(upload: StringIO.new(fixture_bytes("alpha.png")), uploader: video.uploader)

      expect(files_under(root).size).to eq(1)
      expect(files_holding(fixture_bytes("alpha.png"), root)).to be_empty
    end
  end

  it "keeps the video's pick, and no poster or blob, when an uploaded poster can't be sealed" do
    video = create(:stored_file, kind: "video", state: "ready")
    allow(StoredFile::Original).to receive(:key).and_raise(ActiveRecord::Encryption::Errors::Configuration)

    expect { video.replace_poster!(upload: StringIO.new(fixture_bytes("alpha.png")), uploader: video.uploader) }.to raise_error(ActiveRecord::Encryption::Errors::Configuration)

    expect(video.reload).to have_attributes(edits: {}, children: [])
    expect(ActiveStorage::Blob.count).to eq(0)
  end

  def video_with_poster
    video = create(:stored_file, kind: "video", state: "ready")
    [ video, create(:stored_file, parent: video, kind: "image", slot: "poster", state: "ready", uploader: video.uploader) ]
  end

  it "keeps the earlier poster shown and no new row or blob, and raises why, when storage refuses an uploaded poster" do
    video, earlier = video_with_poster
    refuse_sealed_bytes

    perform_enqueued_jobs(except: StoredFile::ProcessJob) do
      expect { video.replace_poster!(upload: StringIO.new(fixture_bytes("alpha.png")), uploader: video.uploader) }.to raise_error(Errno::ENOSPC)
    end

    expect(video.reload.children).to eq([ earlier ])
    expect(video.player_children.poster).to eq(earlier)
    expect(ActiveStorage::Blob.count).to eq(0)
    expect(StoredFile::ProcessJob).not_to have_been_enqueued
  end

  it "keeps the earlier poster and no new row when storage refuses an uploaded poster as the caller's transaction commits" do
    video, earlier = video_with_poster
    refuse_sealed_bytes

    expect do
      StoredFile.transaction { video.replace_poster!(upload: StringIO.new(fixture_bytes("alpha.png")), uploader: video.uploader) }
    end.to raise_error(Errno::ENOSPC)

    expect(video.reload.children).to eq([ earlier ])
  end

  it "keeps the earlier poster and no new row when an uploaded poster's job can't be queued" do
    video, earlier = video_with_poster
    allow(StoredFile::ProcessJob).to receive(:perform_later) { StoredFile.current_transaction.after_commit { raise ActiveJob::EnqueueError } }

    expect { video.replace_poster!(upload: StringIO.new(fixture_bytes("alpha.png")), uploader: video.uploader) }.to raise_error(ActiveJob::EnqueueError)

    expect(video.reload.children).to eq([ earlier ])
  end

  # The temporary file each poster frame was written to, and its bytes, as the sealing reads them.
  def poster_frames
    frames = { files: [], bytes: [] }
    allow(Tempfile).to receive(:new).and_wrap_original do |original, *args, **options|
      original.call(*args, **options).tap { frames[:files] << it if Array(args.first).first == "picture" }
    end
    allow(StoredFile::Original).to receive(:encrypt_file).and_wrap_original do |original, path, **options|
      frames[:bytes] << File.binread(path) if File.basename(path).start_with?("picture")
      original.call(path, **options)
    end
    frames
  end

  it "stores a video's own poster frame sealed, holding its bytes nowhere in storage, and deletes the temporary file" do
    turn_video_on
    frames = poster_frames
    poster = nil

    with_own_storage do |root|
      stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
      stored_file.process(revision)
      poster = stored_file.reload.poster

      expect(poster).to be_upload_sealed
      expect(poster.opened_upload.read).to eq(frames[:bytes].sole)
      expect(files_holding(frames[:bytes].sole, root)).to be_empty
    end
    expect(frames[:files].sole.path).to be_nil
  end

  it "stores a picked frame sealed, and deletes its temporary file" do
    turn_video_on
    stored_file = ready_video
    frames = poster_frames
    stored_file.pick_poster_frame!(1, by: stored_file.uploader)

    perform_enqueued_jobs(only: StoredFile::PosterJob)

    poster = waiting_posters(stored_file).sole
    expect(poster).to be_upload_sealed
    expect(poster.opened_upload.read).to eq(frames[:bytes].sole)
    expect(frames[:files].sole.path).to be_nil
  end

  it "leaves a cleaned video ready, with no poster, blob or temporary file, when storage refuses the poster's bytes" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
    sealed = stored_file.upload.blob
    frames = poster_frames
    allow(ActiveStorage::Blob.service).to receive(:upload).and_wrap_original do |original, *args, **options|
      stored_file.children.exists?(slot: "poster") ? raise(Errno::ENOSPC) : original.call(*args, **options)
    end
    allow(Rails.error).to receive(:report).and_call_original

    perform_enqueued_jobs(except: StoredFile::ProcessJob) { stored_file.process(revision) }

    expect(stored_file.reload).to have_attributes(state: "ready", poster: nil)
    expect(unattached_blobs).to be_empty
    expect([ stored_file.upload.attached?, stored_file.original.blob ]).to eq([ false, sealed ])
    expect(StoredFile::ProcessJob).not_to have_been_enqueued
    expect(Rails.error).to have_received(:report).with(Errno::ENOSPC, hash_including(handled: true))
    expect(frames[:files].sole.path).to be_nil
  end

  it "leaves the video ready and its readers refreshed, reporting both errors, when the refused poster can't be released either" do
    turn_video_on
    holder = TestHolder.create!(workspace: create(:workspace))
    stored_file, revision = processing_video("phone.mov", workspace: holder.workspace, holder:)
    reported = []
    stuck = IOError.new("queue away")
    allow(ActiveStorage::Blob.service).to receive(:upload).and_wrap_original do |original, *args, **options|
      stored_file.children.exists?(slot: "poster") ? raise(Errno::ENOSPC) : original.call(*args, **options)
    end
    allow(ActiveStorage::PurgeJob).to receive(:perform_later).and_raise(stuck)
    allow(Rails.error).to receive(:report).and_wrap_original { |original, error, **options| reported << error.class and original.call(error, **options) }
    allow(Turbo::StreamsChannel).to receive(:broadcast_refresh_to).and_call_original

    stored_file.process(revision)

    expect(stored_file.reload.state).to eq("ready")
    expect(reported).to contain_exactly(Errno::ENOSPC, IOError)
    expect(Turbo::StreamsChannel).to have_received(:broadcast_refresh_to).with(holder)
  end

  it "keeps its poster when a raw upload can't be purged" do
    turn_video_on
    stored_file = hold_raw_upload_from_before(create(:stored_file, kind: "video", state: "processing", workspace: create(:workspace)), video_bytes("phone.mov"), declared: "video/mp4")
    raw = stored_file.upload.blob
    allow(raw.service).to receive(:delete).and_call_original
    allow(raw.service).to receive(:delete).with(raw.key).and_raise(Errno::EIO)

    expect { stored_file.process(stored_file.revision) }.to raise_error(Errno::EIO)

    expect(stored_file.reload.state).to eq("ready")
    expect(stored_file.poster).to be_upload_sealed
  end

  it "deletes the poster frame's temporary file when an edit moved the video on" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
    allow(StoredFile::VideoCleaning).to receive(:clean).and_wrap_original { |original, *args, **options| original.call(*args, **options).tap { stored_file.bump_revision! } }
    frames = poster_frames

    stored_file.process(revision)

    expect(frames[:files].sole.path).to be_nil
  end

  it "deletes the poster frame's temporary file when ffmpeg fails after writing to it" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original do |original, source, output, args, **options|
      original.call(source, output, args, **options).tap { raise Errno::ENOSPC if args.include?("image2") }
    end
    frames = poster_frames

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "ready", poster: nil)
    expect(frames[:files].sole.path).to be_nil
  end

  it "deletes the poster frame's temporary file when the video can't be made ready" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
    frames = poster_frames
    allow(StoredFile).to receive(:transaction).and_wrap_original { |original, *args, **options, &block| frames[:files].any? ? raise(IOError) : original.call(*args, **options, &block) }

    expect { stored_file.process(revision) }.to raise_error(IOError)

    expect(frames[:files].sole.path).to be_nil
  end

  it "refuses bytes that are not an image as a poster, and a poster for a file that is not a video, keeping nothing" do
    video = create(:stored_file, kind: "video", state: "ready")
    image = create(:stored_file, kind: "image", state: "ready")

    expect { video.replace_poster!(upload: StringIO.new(fixture_bytes("sample.pdf")), uploader: video.uploader) }.to raise_error(HoldsFiles::WrongKind)
    expect { image.replace_poster!(upload: StringIO.new(fixture_bytes("alpha.png")), uploader: image.uploader) }.to raise_error(HoldsFiles::WrongKind)

    expect(StoredFile.where(slot: "poster")).to be_empty
  end

  it "takes the first frame of a video shorter than a second" do
    turn_video_on
    stored_file, revision = processing_video("uhd.mp4", workspace: create(:workspace))
    seeks = poster_seeks

    stored_file.process(revision)

    expect(seeks).to eq([ %w[cleaned 0] ])
    expect(stored_file.reload.poster).to have_attributes(kind: "image", slot: "poster", state: "processing")
  end

  it "seeks a poster by the picture's own length, so a short picture under a longer sound gives its first frame" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
    seeks = poster_seeks
    allow(StoredFile::MediaTools).to receive(:probe).and_wrap_original do |original, path|
      original.call(path).tap { |report| report["streams"].find { it["codec_type"] == "video" }["duration"] = "0.4" if File.basename(path).start_with?("cleaned") }
    end

    stored_file.process(revision)

    expect(stored_file.reload.details["duration"]).to be_within(0.2).of(2)
    expect(seeks).to eq([ %w[cleaned 0] ])
    expect(stored_file.poster.upload.blob.byte_size).to be_positive
  end

  # Unattached blobs, which no sweep but the daily one would ever remove.
  def unattached_blobs = ActiveStorage::Blob.where.missing(:attachments)

  it "leaves a cleaned video ready without a poster when its frame cannot be made, reporting why and keeping no blob" do
    turn_video_on
    failures = [ StoredFile::Cleaning::Refused.new(:not_allowed), HotCell::TransientFailure.new("cell restarting"), Errno::ENOSPC.new ]
    allow(Rails.error).to receive(:report).and_call_original

    states = failures.map do |failure|
      stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
      allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original { |original, source, output, args| args.include?("image2") ? raise(failure) : original.call(source, output, args) }
      stored_file.process(revision)
      [ stored_file.reload.state, stored_file.poster, stored_file.file.attached? ]
    end

    expect(states).to all(eq([ "ready", nil, true ]))
    expect(unattached_blobs).to be_empty
    failures.each { |failure| expect(Rails.error).to have_received(:report).with(failure, hash_including(handled: true)) }
  end

  it "leaves a cleaned video ready without a poster when the poster's own record cannot be made, keeping no blob" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
    allow(StoredFile::ProcessJob).to receive(:perform_later).and_wrap_original { |original, file, *rest| file.slot == "poster" ? raise(ActiveRecord::RecordInvalid) : original.call(file, *rest) }
    allow(Rails.error).to receive(:report).and_call_original

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "ready", poster: nil)
    expect(unattached_blobs).to be_empty
    expect(Rails.error).to have_received(:report).with(ActiveRecord::RecordInvalid, hash_including(handled: true))
  end

  it "purges what it made, and makes no poster, when an edit moves the video on after its poster frame failed" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original do |original, source, output, args|
      next original.call(source, output, args) unless args.include?("image2")

      stored_file.bump_revision!
      raise StoredFile::Cleaning::Refused.new(:not_allowed)
    end

    stored_file.process(revision)

    expect(stored_file.reload.poster).to be_nil
    expect(unattached_blobs).to be_empty
  end

  it "makes no poster from a frame ffmpeg wrote empty" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original { |original, source, output, args| original.call(source, output, args) unless args.include?("image2") }

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "ready", poster: nil)
    expect(unattached_blobs).to be_empty
  end

  it "answers its poster, not another child it has" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
    caption = stored_file.children.create!(kind: "caption", uploader: stored_file.uploader, workspace: stored_file.workspace, state: "waiting")

    stored_file.process(revision)

    expect(stored_file.reload.poster).to have_attributes(kind: "image", slot: "poster").and(satisfy { it != caption })
  end

  it "keeps a video's attached picture as no cover: its poster is a frame" do
    turn_video_on
    covered = Dir.mktmpdir("covered") do |directory|
      system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=c=gray:s=64x64:d=1", "-frames:v", "1", File.join(directory, "cover.png"), exception: true)
      system("ffmpeg", "-v", "error", "-i", File.join(@made_videos, "two_audio.mp4"), "-i", File.join(directory, "cover.png"), "-map", "0:v", "-map", "0:a:0", "-map", "1",
             "-c:v:0", "copy", "-c:a", "copy", "-c:v:1", "png", "-disposition:v:1", "attached_pic", File.join(directory, "covered.mp4"), exception: true)
      File.binread(File.join(directory, "covered.mp4"))
    end
    stored_file, revision = processing_upload(covered, kind: "video", workspace: create(:workspace))

    stored_file.process(revision)

    expect(stored_file.reload.children.pluck(:slot)).to eq(%w[poster])
  end

  it "makes no poster for a video it refuses" do
    turn_video_on
    stored_file, revision = processing_video("cover_only.mp4", workspace: create(:workspace))

    stored_file.process(revision)

    expect(stored_file.reload.children).to be_empty
    expect(unattached_blobs).to be_empty
  end

  it "leaves no poster, and no poster frame in storage, when an edit moved the video on while it was cleaned" do
    turn_video_on
    stored_file, revision = processing_video("phone.mov", workspace: create(:workspace))
    allow(StoredFile::VideoCleaning).to receive(:clean).and_wrap_original { |original, *args, **options| original.call(*args, **options).tap { stored_file.bump_revision! } }

    stored_file.process(revision)

    expect(stored_file.reload.children).to be_empty
    expect(unattached_blobs).to be_empty
  end

  it "keeps the cleaned file's length, never the upload's claim" do
    turn_video_on
    stored_file, revision = processing_video("long_header_short.mkv", workspace: create(:workspace))
    allow(StoredFile::MediaCleaning).to receive(:duration).and_call_original

    stored_file.process(revision)

    expect(stored_file.reload.details["duration"]).to be_within(0.2).of(6)
    expect(StoredFile::MediaCleaning).to have_received(:duration).once.with(end_with(".mp4"))
  end

  it "makes a video with no sound ready, with its length" do
    turn_video_on
    stored_file, revision = processing_video("tracks.mov", workspace: create(:workspace))

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "ready", failure: nil)
    expect(stored_file.details["duration"]).to be_within(0.2).of(1)
  end

  it "refuses a file holding only sound as no_video" do
    turn_video_on
    stored_file, revision = processing_video("cover_only.mp4", workspace: create(:workspace))

    stored_file.process(revision)

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "no_video")
  end

  it "cleans within the workspace's own video limits" do
    turn_video_on
    workspace = create(:workspace, file_limits: { "video" => { "seconds" => 5, "short_side" => 720, "frames_per_second" => 24 } })
    stored_file, revision = processing_video("tracks.mov", workspace:)
    allow(StoredFile::VideoCleaning).to receive(:clean).and_call_original

    stored_file.process(revision)

    expect(StoredFile::VideoCleaning).to have_received(:clean).with(anything, seconds: 5, short_side: 720, fps: 24, audio_track: nil, video_track: nil)
  end
end
