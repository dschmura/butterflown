require "rails_helper"

# The text subtitles inside an uploaded video, offered to its owner as hidden captions, through the real ffmpeg.
RSpec.describe StoredFile, "subtitles inside a video", media_tools: %w[ffmpeg ffprobe exiftool perl] do
  include StoredFileFixtures
  include ActiveJob::TestHelper

  # One language per subtitle stream; nil leaves a stream's language out.
  def subtitled_video(*languages, container: "mkv", codec: "subrip", words: "Planted")
    Dir.mktmpdir("subtitled") do |directory|
      inputs = languages.each_index.flat_map do |index|
        path = File.join(directory, "#{index}.srt")
        File.write(path, "1\n00:00:00,100 --> 00:00:00,900\n#{words} #{index}\n")
        [ "-i", path ]
      end
      named = languages.each_with_index.flat_map { |language, index| language ? [ "-metadata:s:s:#{index}", "language=#{language}" ] : [] }
      made = File.join(directory, "made.#{container}")
      system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc2=s=64x36:r=10:d=1", *inputs, "-map", "0:v", *(1..languages.size).flat_map { [ "-map", it.to_s ] },
             "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", "-c:s", codec, *named, made, exception: true)
      File.binread(made)
    end
  end

  def made_ready(bytes, workspace: create(:workspace), **attributes)
    switch_video_on
    video, revision = processing_upload(bytes, kind: "video", workspace:, **attributes)
    perform_enqueued_jobs { video.process(revision) }
    video.reload
  end

  it "keeps each one as a caption in its language that only the owner sees until it is shown" do
    video = made_ready(subtitled_video("eng", "fre"))

    expect(video.state).to eq("ready")
    expect(video.captions.map { [ it.state, it.language, it.label, it.edits["shown"] ] }).to eq([ [ "ready", "en", "English", false ], [ "ready", "fr", "Français", false ] ])
    expect(video.captions.map { it.file.download[/Planted \d/] }).to eq([ "Planted 0", "Planted 1" ])
    expect(video.player_children.captions).to be_empty
  end

  it "reads an MP4's own subtitles as well" do
    video = made_ready(subtitled_video("spa", container: "mp4", codec: "mov_text"))

    expect(video.captions.sole).to have_attributes(state: "ready", language: "es")
  end

  it "numbers a second one in a language, and keeps one whose language it does not know without a name" do
    video = made_ready(subtitled_video("eng", "eng", nil, "qaa"))

    expect(video.captions.map { [ it.language, it.label, it.edits["track"] ] }).to eq([ [ "en", "English", 0 ], [ "en", "English 2", 1 ], [ nil, nil, 2 ], [ nil, nil, 3 ] ])
  end

  it "reads them once, so one its owner removed or showed stays so when the video is prepared again" do
    video = made_ready(subtitled_video("eng", "fre"))
    english, french = video.captions.to_a
    english.release!
    french.show_caption!(true, by: video.uploader)

    perform_enqueued_jobs { video.reprocess!(by: video.uploader, edits: { "poster_at" => 0 }) }

    expect(video.reload.state).to eq("ready")
    expect(video.captions.to_a).to eq([ french ])
    expect(video.captions.sole.edits["shown"]).to be(true)
  end

  it "skips one with no words, and the video is ready all the same" do
    wordless = made_ready(subtitled_video("eng", words: "<i></i>").sub("<i></i> 0", "<i></i>  "))

    expect([ wordless.state, wordless.captions.count ]).to eq([ "ready", 0 ])
  end

  it "asks the media tools for no words from picture subtitles" do
    bytes = subtitled_video("eng")
    allow(StoredFile::MediaTools).to receive(:probe).and_wrap_original do |original, path|
      original.call(path).tap { |report| report["streams"].each { it["codec_name"] = "dvd_subtitle" if it["codec_type"] == "subtitle" } }
    end
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_call_original

    video = made_ready(bytes)

    expect([ video.state, video.captions.count ]).to eq([ "ready", 0 ])
    expect(StoredFile::MediaTools).not_to have_received(:ffmpeg).with(anything, anything, include("webvtt"), any_args)
  end

  it "leaves a caption its owner added in the same language alone" do
    switch_video_on
    video, revision = processing_upload(subtitled_video("eng"), kind: "video", workspace: create(:workspace))
    added = create(:stored_file, parent: video, workspace: video.workspace, uploader: video.uploader, kind: "caption", state: "ready", edits: { "language" => "en", "shown" => true })

    perform_enqueued_jobs { video.process(revision) }

    expect(video.captions.map { [ it.state, it.edits["shown"] ] }).to eq([ [ "ready", true ], [ "ready", false ] ])
    expect(video.captions.first).to eq(added)
  end

  it "reads no more than its limit of them" do
    stub_const("StoredFile::EmbeddedCaptions::MOST", 2)

    video = made_ready(subtitled_video("eng", "fre", "spa"))

    expect(video.captions.map(&:language)).to eq(%w[en fr])
  end

  it "reads none while captions are turned off in the workspace" do
    video = made_ready(subtitled_video("eng"), workspace: create(:workspace, file_limits: { "caption" => { "enabled" => false } }))

    expect([ video.state, video.captions.count ]).to eq([ "ready", 0 ])
  end

  it "leaves the video ready, and reports the error, when reading them fails" do
    allow(Rails.error).to receive(:report)
    bytes = subtitled_video("eng")
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original do |original, *args, **options|
      raise StoredFile::Cleaning::Refused.new(:not_allowed) if args.third.include?("webvtt")

      original.call(*args, **options)
    end

    video = made_ready(bytes)

    expect([ video.state, video.captions.count ]).to eq([ "ready", 0 ])
    expect(Rails.error).to have_received(:report).with(instance_of(StoredFile::Cleaning::Refused), hash_including(handled: true, source: "stored_file.captions"))
  end
end
