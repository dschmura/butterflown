require "rails_helper"

# What a video keeps after cleaning: its picture upright in H.264 and one sound in AAC, in an MP4 bounded by frames, and nothing else.
RSpec.describe StoredFile::VideoCleaning, skip: (%w[ffmpeg ffprobe exiftool perl].all? { |tool| ENV.fetch("PATH").split(File::PATH_SEPARATOR).any? { File.executable?(File.join(it, tool)) } } || ENV["GITHUB_ACTIONS"].present? ? false : "ffmpeg, ffprobe, exiftool and perl must be on the PATH (on GitHub Actions their absence fails)") do
  before(:context) do
    @clips = Dir.mktmpdir("clips")
    system("sh", Rails.root.join("spec/fixtures/files/stored_files/video/make.sh").to_s, @clips, out: File::NULL, exception: true)
  end

  after(:context) { FileUtils.remove_entry(@clips) }

  after { Array(@cleaned_here).each(&:discard) }

  def clip_path(name) = name.start_with?("/") ? name : File.join(@clips, name)

  def limits = { seconds: 600, short_side: 1080, fps: 60 }

  def clean(name, **options)
    File.open(clip_path(name), "rb") { |io| described_class.clean(io, **limits.merge(options)) }.tap { (@cleaned_here ||= []) << it }
  end

  def refusal_reason(name, **options)
    clean(name, **options)
    nil
  rescue StoredFile::Cleaning::Refused => error
    error.reason
  end

  # ffprobe in full, for what the app's probe does not keep: pixel format, colour, side data and frame counts.
  def full_probe(path)
    output, status = Open3.capture2("ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", "-count_frames", path)
    status.success? ? JSON.parse(output) : raise("ffprobe failed on #{path}")
  end

  def streams_of(path) = full_probe(path)["streams"].map { it.values_at("codec_type", "codec_name") }

  def exiftool_keys(path)
    output, = Open3.capture2("exiftool", "-j", "-a", "-G1", path)
    JSON.parse(output).first.keys
  end

  def audio_seconds(path)
    pcm, = Open3.capture2("ffmpeg", "-v", "error", "-i", path, "-map", "0:a:0", "-ac", "1", "-ar", "8000", "-f", "s16le", "-")
    pcm.bytesize / 16_000.0
  end

  # Changes what a probe reports for the upload (a file no ffmpeg call wrote) or for the encoded MP4, never for the measured sound.
  # Answers the argument lists of the MP4 encodes, filled as they run.
  def change_report_of(target)
    written = []
    encodes = []
    allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original do |original, source, output, args|
      written << output
      encodes << args if output.end_with?(".mp4")
      original.call(source, output, args)
    end
    allow(StoredFile::MediaTools).to receive(:probe).and_wrap_original do |original, path|
      chosen = target == :upload ? !written.include?(path) : path.end_with?(".mp4") && written.include?(path)
      original.call(path).tap { |report| yield report if chosen }
    end
    encodes
  end

  def pairs(args) = args.each_cons(2).to_a

  def change_output_report(&) = change_report_of(:output, &)

  def output_video(report) = report["streams"].find { it["codec_type"] == "video" }

  describe ".clean" do
    it "makes a rotated phone clip an upright H.264 and AAC MP4, with its index before its media and no rotation left" do
      cleaned = clean("phone.mov")
      report = full_probe(cleaned.path)
      bytes = File.binread(cleaned.path)

      expect(cleaned).to have_attributes(content_type: "video/mp4", extension: "mp4", width: 64, height: 96, bytes: nil, path: a_string_ending_with(".mp4"))
      expect(report["streams"].map { it.values_at("codec_type", "codec_name") }).to eq([ %w[video h264], %w[audio aac] ])
      expect(report["streams"].first.values_at("width", "height")).to eq([ 64, 96 ])
      expect(report["streams"].first["side_data_list"].to_a).to be_empty
      expect(bytes.index("moov")).to be < bytes.index("mdat")
    end

    it "leaves no position, make, model, software, title or comment that exiftool reads, where the phone clip had them" do
      wanted = /GPS|ISO6709|location|Make|Model|Software|Title|Comment|Author|Artist|Creator/i

      cleaned = clean("phone.mov")

      expect(exiftool_keys(clip_path("phone.mov")).grep(wanted)).to include("Keys:GPSCoordinates", "Keys:Make", "Keys:Model", "Keys:Software")
      expect(exiftool_keys(cleaned.path).grep(wanted)).to be_empty
      expect(File.binread(cleaned.path)).not_to include("Planted", "+12.3456")
    end

    it "brings 4K at 120 frames a second down to 1080p at 60, keeping its shape" do
      cleaned = clean("uhd.mp4")
      video = full_probe(cleaned.path)["streams"].first

      expect(video.values_at("width", "height", "r_frame_rate")).to eq([ 1920, 1080, "60/1" ])
      expect(cleaned).to have_attributes(width: 1920, height: 1080)
    end

    it "fits a portrait picture far taller than 1080p inside 1920 by 1080, keeping its shape" do
      cleaned = clean("tall.mp4")
      video = full_probe(cleaned.path)["streams"].first

      expect(video.values_at("width", "height")).to eq([ 506, 1920 ])
      expect(cleaned).to have_attributes(width: 506, height: 1920)
    end

    it "drops a data track and a subtitle stream, and keeps a video with no sound as video alone" do
      cleaned = clean("tracks.mov")

      expect(streams_of(clip_path("tracks.mov")).map(&:first)).to eq(%w[video subtitle data])
      expect(streams_of(cleaned.path)).to eq([ %w[video h264] ])
    end

    it "tonemaps an HDR clip, and an HDR10 one carrying mastering and light-level metadata, to 8-bit bt709 wherever ffmpeg has zscale, and never skips that on GitHub Actions" do
      ffmpeg_can_tonemap = StoredFile::MediaTools.tonemapping?
      skip "this ffmpeg has no zscale (it was built without zimg); the cell's and GitHub Actions' packaged ffmpeg have it" unless ffmpeg_can_tonemap || ENV["GITHUB_ACTIONS"].present?

      cleaned = ffmpeg_can_tonemap && %w[hdr.mp4 hdr10.mp4].map { clean(it) }

      expect(ffmpeg_can_tonemap).to be(true), "GitHub Actions' ffmpeg must have zscale, or HDR tonemapping goes unproven"
      expect(cleaned.map { full_probe(it.path)["streams"].first.values_at("pix_fmt", "color_primaries", "color_transfer") }).to all(eq(%w[yuv420p bt709 bt709]))
    end

    it "refuses as not_cleaned an output carrying any side data at all, an HDR10 description included" do
      side_data = [ "Mastering display metadata", "Content light level metadata", "Spherical Mapping" ]

      reasons = side_data.map do |type|
        change_output_report { |report| output_video(report)["side_data_list"] = [ { "side_data_type" => type } ] }
        refusal_reason("tracks.mov")
      end

      expect(reasons).to all(eq(:not_cleaned))
    end

    it "deletes the mastering-display and light-level boxes an HDR10 encoder wrote, which an SDR output would otherwise keep" do
      cleaned = clean("mastered.mp4")

      expect(full_probe(cleaned.path)["streams"].first["side_data_list"].to_a).to be_empty
    end

    it "cleans a clip of uneven frame times at its average rate, not the far higher rate its times suggest" do
      upload = full_probe(clip_path("vfr.mp4"))["streams"].first

      cleaned = clean("vfr.mp4")

      expect(upload.values_at("r_frame_rate", "avg_frame_rate")).to eq(%w[240/1 20000/669])
      expect(full_probe(cleaned.path)["streams"].first.values_at("r_frame_rate", "nb_read_frames")).to eq(%w[5979/200 60])
    end

    it "takes a WebM's claimed rate, under the limit, where it names no average" do
      upload = full_probe(clip_path("vfr.webm"))["streams"].first

      cleaned = clean("vfr.webm")

      expect(upload.values_at("r_frame_rate", "avg_frame_rate")).to eq(%w[48/1 0/0])
      expect(full_probe(cleaned.path)["streams"].first["r_frame_rate"]).to eq("48/1")
    end

    it "refuses an HDR clip as media_tool_missing where ffmpeg cannot tonemap, encoding nothing" do
      allow(StoredFile::MediaTools).to receive(:tonemapping?).and_return(false)
      allow(StoredFile::MediaTools).to receive(:ffmpeg).and_call_original

      reason = refusal_reason("hdr.mp4")

      expect(reason).to eq(:media_tool_missing)
      expect(StoredFile::MediaTools).not_to have_received(:ffmpeg)
    end

    it "tonemaps HDR, and only HDR, through zscale and tonemap before the pixel format" do
      allow(StoredFile::MediaTools).to receive(:tonemapping?).and_return(true)
      allow(StoredFile::MediaTools).to receive(:ffmpeg)

      %w[hdr.mp4 tracks.mov].each { refusal_reason(it) }

      expect(StoredFile::MediaTools).to have_received(:ffmpeg).with(anything, anything, include("fps=10,scale=64:36,#{described_class::TONEMAP},format=yuv420p,#{described_class::SDR_ONLY}"))
      expect(StoredFile::MediaTools).to have_received(:ffmpeg).with(anything, anything, include("fps=10,scale=64:36,format=yuv420p,#{described_class::SDR_ONLY}"))
    end

    it "still cleans a clip that is not HDR where ffmpeg cannot tonemap" do
      allow(StoredFile::MediaTools).to receive(:tonemapping?).and_return(false)

      cleaned = clean("tracks.mov")

      expect(cleaned.content_type).to eq("video/mp4")
    end

    it "refuses a clip whose timestamps hide its length rather than keep more than the limit" do
      claimed = full_probe(clip_path("squeezed.mp4"))["format"]["duration"].to_f

      reason = refusal_reason("squeezed.mp4", seconds: 3)

      expect(claimed).to be < 3
      expect(reason).to eq(:too_long)
    end

    it "cuts a clip whose header claims less than its frames run to the limit, picture and sound" do
      claimed = full_probe(clip_path("long_header_short.mkv"))["format"]["duration"].to_f

      cleaned = clean("long_header_short.mkv", seconds: 3)
      video = full_probe(cleaned.path)["streams"].first

      expect(claimed).to be < 3
      expect(video["nb_read_frames"].to_i).to be <= 30
      expect(video["duration"].to_f).to be <= 3.05
      expect(audio_seconds(cleaned.path)).to be <= 3.05
    end

    it "holds a picture-only clip whose timestamps are stretched to the limit by its frame count" do
      cleaned = clean("stretched.mkv", seconds: 3)
      video = full_probe(cleaned.path)["streams"].first

      expect(streams_of(cleaned.path)).to eq([ %w[video h264] ])
      expect(video["nb_read_frames"].to_i).to be <= 30
      expect(video["duration"].to_f).to be <= 3.05
    end

    it "refuses a clip whose header claims more than the seconds given, encoding nothing" do
      allow(StoredFile::MediaTools).to receive(:ffmpeg).and_call_original

      reason = refusal_reason("phone.mov", seconds: 1)

      expect(reason).to eq(:too_long)
      expect(StoredFile::MediaTools).not_to have_received(:ffmpeg)
    end

    it "pins the encode's contract: a constant frame rate, a frame count, a length, and scale numbers worked out here" do
      allow(StoredFile::MediaTools).to receive(:ffmpeg).and_call_original

      clean("uhd.mp4", seconds: 10)

      expect(StoredFile::MediaTools).to have_received(:ffmpeg).with(anything, end_with(".mp4"), satisfy { |args|
        [ %W[-vf fps=60,scale=1920:1080,format=yuv420p,#{described_class::SDR_ONLY}], %w[-r 60], %w[-frames:v 600], %w[-t 10], %w[-a53cc 0], %w[-maxrate 6M], %w[-bufsize 12M] ]
          .all? { pairs(args).include?(it) } &&
          (%w[-map_metadata -1 -map_chapters -1 -fflags +bitexact -dn -sn -c:v libx264 -c:a aac -movflags +faststart -f mp4] - args).empty?
      })
    end

    it "keeps a frame rate the clip claims under the limit" do
      allow(StoredFile::MediaTools).to receive(:ffmpeg).and_call_original

      clean("tracks.mov")

      expect(StoredFile::MediaTools).to have_received(:ffmpeg).with(anything, anything, satisfy { pairs(it).include?(%W[-vf fps=10,scale=64:36,format=yuv420p,#{described_class::SDR_ONLY}]) && pairs(it).include?(%w[-frames:v 6000]) })
    end

    it "takes the limit as the rate of a clip that claims and averages none, or less than a frame a second" do
      claims = [ "0/0", "1/1000" ]

      encodes = claims.flat_map do |claim|
        change_report_of(:upload) { |report| report["streams"].first.merge!("r_frame_rate" => claim, "avg_frame_rate" => claim) }.tap { clean("tracks.mov") }
      end

      expect(encodes.size).to eq(2)
      expect(encodes.map { pairs(it) }).to all(include(%W[-vf fps=60,scale=64:36,format=yuv420p,#{described_class::SDR_ONLY}], %w[-frames:v 36000]))
    end

    it "cleans each container a video arrives in, whatever it is named" do
      Dir.mktmpdir("renamed") do |directory|
        renamed = File.join(directory, "notes.txt").tap { FileUtils.cp(clip_path("plain.webm"), it) }

        types = [ "plain.mkv", "plain.m4v", renamed, "tracks.mov", "two_audio.mp4" ].to_h { [ File.basename(it), clean(it).content_type ] }

        aggregate_failures { types.each { |name, type| expect(type).to eq("video/mp4"), "#{name} came out as #{type.inspect}" } }
      end
    end

    it "keeps the first audio stream, or the one it is given" do
      first = clean("two_audio.mp4")
      second = clean("two_audio.mp4", audio_track: 1)

      expect(audio_seconds(first.path)).to be_within(0.1).of(2.0)
      expect(audio_seconds(second.path)).to be_within(0.1).of(1.0)
    end

    it "refuses a track the file does not have, or one that is not a whole number from zero, as not_allowed" do
      reasons = [ { audio_track: 2 }, { video_track: 1 }, { audio_track: -1 }, { video_track: "0" } ].map { refusal_reason("two_audio.mp4", **it) }

      expect(reasons).to all(eq(:not_allowed))
    end

    it "refuses a Matroska file holding only sound, as no_video" do
      reason = refusal_reason("sound_only.mkv")

      expect(reason).to eq(:no_video)
    end

    it "refuses an MP4 holding only sound and its cover picture, as no_video" do
      reason = refusal_reason("cover_only.mp4")

      expect(reason).to eq(:no_video)
    end

    it "refuses an M4A by its bytes as not video, though ffmpeg would open it, as not_allowed" do
      reason = refusal_reason("sound.m4a")

      expect(reason).to eq(:not_allowed)
    end

    it "refuses bytes that are not video, as not_allowed" do
      Dir.mktmpdir("photo") do |directory|
        photo = File.join(directory, "photo.mp4").tap { FileUtils.cp(file_fixture("stored_files/details.jpg"), it) }

        reason = refusal_reason(photo)

        expect(reason).to eq(:not_allowed)
      end
    end

    it "refuses as not_cleaned an output that is not one H.264 video and at most one AAC sound" do
      changes = [
        ->(report) { report["streams"] << { "codec_type" => "video", "codec_name" => "h264", "width" => 64, "height" => 36 } },
        ->(report) { output_video(report)["codec_name"] = "hevc" },
        ->(report) { report["streams"] += Array.new(2) { { "codec_type" => "audio", "codec_name" => "aac" } } },
        ->(report) { report["streams"] << { "codec_type" => "audio", "codec_name" => "mp3" } },
        ->(report) { report["streams"] << { "codec_type" => "subtitle", "codec_name" => "mov_text" } }
      ]

      reasons = changes.map do |change|
        change_output_report(&change)
        refusal_reason("tracks.mov")
      end

      expect(reasons).to all(eq(:not_cleaned))
    end

    it "refuses as not_cleaned an output over the size, rate or length limit, or still rotated" do
      changes = [
        ->(report) { output_video(report).merge!("width" => 1920, "height" => 1081) },
        ->(report) { output_video(report).merge!("width" => 1922, "height" => 1080) },
        ->(report) { output_video(report)["r_frame_rate"] = "61/1" },
        ->(report) { report["format"]["duration"] = "602" },
        ->(report) { output_video(report)["duration"] = "602" },
        ->(report) { output_video(report)["side_data_list"] = [ { "side_data_type" => "Display Matrix", "rotation" => 90 } ] }
      ]

      reasons = changes.map do |change|
        change_output_report(&change)
        refusal_reason("tracks.mov")
      end

      expect(reasons).to all(eq(:not_cleaned))
    end

    # Writes an XMP position, which ffprobe never reads, into the given encodes' MP4s as ffmpeg finishes each; answers each planted file's tags.
    def planting_a_position_in(*encodes)
      count = 0
      planted = []
      allow(StoredFile::MediaTools).to receive(:ffmpeg).and_wrap_original do |original, source, output, args|
        original.call(source, output, args).tap do
          next unless output.end_with?(".mp4") && encodes.include?(count += 1)

          system("exiftool", "-q", "-overwrite_original", "-XMP-exif:GPSLatitude=12.34", "-XMP-exif:GPSLatitudeRef=N", output, exception: true)
          planted << exiftool_keys(output)
        end
      end
      planted
    end

    it "refuses as not_cleaned an output exiftool still finds a position in, where ffprobe sees none" do
      planted = planting_a_position_in(1)

      reason = refusal_reason("tracks.mov")

      expect(planted).to match([ include("XMP-exif:GPSLatitude") ])
      expect(reason).to eq(:not_cleaned)
    end

    it "refuses as not_cleaned an output still carrying a tag the container did not write" do
      change_output_report { |report| output_video(report)["tags"] = { "encoder" => "Planted Phone 17.2" } }

      reason = refusal_reason("tracks.mov")

      expect(reason).to eq(:not_cleaned)
    end

    it "refuses as media_tool_missing a clean with no exiftool to check it" do
      stub_const("StoredFile::Details::EXIFTOOL", "/nonexistent/exiftool")

      reason = refusal_reason("tracks.mov")

      expect(reason).to eq(:media_tool_missing)
    end

    it "refuses as media_cell_off in production with the cell off, decoding nothing" do
      allow(Rails.env).to receive(:production?).and_return(true)
      allow(Open3).to receive(:popen3).and_call_original

      reason = refusal_reason("tracks.mov")

      expect(reason).to eq(:media_cell_off)
      expect(Open3).not_to have_received(:popen3)
    end

    it "refuses as media_tool_missing where ffprobe is not on the PATH" do
      saved = ENV.fetch("PATH")
      ENV["PATH"] = ""

      reason = refusal_reason("tracks.mov")

      expect(reason).to eq(:media_tool_missing)
    ensure
      ENV["PATH"] = saved
    end

    it "leaves no temporary file behind, cleaned or refused, but the output it hands over" do
      made = []
      allow(Tempfile).to receive(:create).and_wrap_original do |original, *args, **options, &block|
        next original.call(*args, **options).tap { made << it.path } unless block

        original.call(*args, **options) { |file| made << file.path and block.call(file) }
      end
      allow(Dir).to receive(:mktmpdir).and_wrap_original { |original, *args, &block| original.call(*args) { |directory| made << directory and block.call(directory) } }
      planting_a_position_in(2)

      cleaned = clean("tracks.mov")
      refused = [ refusal_reason("tracks.mov"), refusal_reason("squeezed.mp4", seconds: 3) ]

      expect(refused).to eq(%i[not_cleaned too_long])
      expect(Dir).to have_received(:mktmpdir).once
      expect(made.reject { it == cleaned.path }).to all(satisfy { !File.exist?(it) })
      expect(made).to include(cleaned.path)
    end

    it "refuses as not_cleaned, and reports it, an error nothing names" do
      allow(StoredFile::MediaTools).to receive(:probe).and_return({ "format" => "unexpected", "streams" => [ { "codec_type" => "video" } ] })
      allow(Rails.error).to receive(:report)

      reason = refusal_reason("tracks.mov")

      expect(reason).to eq(:not_cleaned)
      expect(Rails.error).to have_received(:report).with(an_instance_of(TypeError), handled: true)
    end

    it "reports the error that stopped it making the output file, not one from tidying up after it" do
      allow(Tempfile).to receive(:create).and_call_original
      allow(Tempfile).to receive(:create).with([ "cleaned", ".mp4" ]).and_raise(Errno::ENOSPC)
      allow(Rails.error).to receive(:report)

      reason = refusal_reason("tracks.mov")

      expect(reason).to eq(:not_cleaned)
      expect(Rails.error).to have_received(:report).with(an_instance_of(Errno::ENOSPC), handled: true)
    end

    it "lets a restarting cell through, so the job retries" do
      allow(StoredFile::MediaTools).to receive(:probe).and_raise(HotCell::TransientFailure)

      expect { clean("tracks.mov") }.to raise_error(HotCell::TransientFailure)
    end
  end
end
