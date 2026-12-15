require "rails_helper"
require "hot_cell/server"

# The media cell's operations, run in this process; most stub ffprobe's and ffmpeg's runs at the tool boundary, and the rest
# run the real tools, which a hung one would leave running until CI's job timeout, so each example has a 120-second deadline.
RSpec.describe "The media cell's operations" do
  around do |example|
    within_example_deadline(120) { example.run }
  end

  def media_operations
    require Rails.root.join("hotcell/media/operations/stored_files_media.rb").to_s
    [ StoredFilesMediaProbe, StoredFilesMediaFfmpeg, StoredFilesMediaLeftovers ]
  end

  def probe_operation = media_operations.first

  def ffmpeg_operation = media_operations[1]

  def leftovers_operation = media_operations.last

  def media_cell_configuration
    configured = nil
    allow(HotCell).to receive(:limits) { |**options| configured = HotCell::Configuration.new(**options) }
    load Rails.root.join("hotcell/media/config.rb").to_s
    configured
  end

  def media_demuxers = "mp3,mov,mp4,m4a,3gp,3g2,mj2,wav,aiff,flac,ogg,matroska,webm,amr,aac"

  def media_decoders
    "mp3float,mp3,aac,aac_fixed,alac,flac,vorbis,opus,amrnb,amrwb,pcm_u8,pcm_s8,pcm_s16le,pcm_s16be,pcm_s24le,pcm_s24be,pcm_s32le," \
      "pcm_s32be,pcm_f32le,pcm_f32be,pcm_f64le,pcm_f64be,pcm_alaw,pcm_mulaw,h264,hevc,vp8,vp9,av1,libdav1d,mpeg4,mov_text,subrip,srt,webvtt,mjpeg,png"
  end

  def tool_answering(instance, output, success: true, commands: [], passes: [])
    status = instance_double(Process::Status, success?: success, exitstatus: success ? 0 : 1)
    allow(instance).to receive(:run_tool) { |*command, pass:, **| commands << command && passes << pass && HotCell::Operation::ToolResult.new(status, output, "") }
    commands
  end

  def probed(output, success: true, **options)
    instance = probe_operation.new
    tool_answering(instance, output, success:)
    File.open(Rails.root.join("spec/fixtures/files/stored_files/details.jpg"), "rb") do |file|
      instance.perform([ instance_double(HotCell::Descriptor, fd_path: file.path, to_io: file) ], [], **options)
    end
  end

  it "answers within the 900 seconds the app waits for the media cell" do
    configuration = media_cell_configuration

    expect(configuration.answer_within).to be < 900
    expect(configuration.limits.to_h).to include(deadline: 880.0, memory: 2048 * 1024**2, file_size: 600 * 1024**2)
    expect(configuration.concurrency).to be_between(1, 2)
  end

  it "declares limits the media cell's own ceiling leaves as they are" do
    ceiling = media_cell_configuration.limits

    media_operations.each { |operation| expect(operation.limits.clamped_to(ceiling).to_h).to eq(operation.limits.to_h) }
  end

  it "probes with ffprobe's JSON of the format, streams and chapters, on the input's own descriptor" do
    instance = probe_operation.new
    passes = []
    commands = tool_answering(instance, { format: {}, streams: [] }.to_json, passes:)

    descriptor = File.open(Rails.root.join("spec/fixtures/files/stored_files/details.jpg"), "rb") do |file|
      file.tap { instance.perform([ instance_double(HotCell::Descriptor, fd_path: file.path, to_io: file) ], []) }
    end

    expect(commands.first).to eq([ "ffprobe", "-v", "error", "-protocol_whitelist", "file,pipe", "-format_whitelist", media_demuxers, "-codec_whitelist", media_decoders,
                                    "-print_format", "json", "-show_format", "-show_streams", "-show_chapters", Rails.root.join("spec/fixtures/files/stored_files/details.jpg").to_s ])
    expect(passes).to eq([ [ descriptor ] ])
  end

  it "answers only the format, stream and chapter fields cleaning reads" do
    format = { format_name: "mov,mp4", duration: "2.0", bit_rate: "128000", tags: { title: "Song" }, filename: "/dev/fd/5", probe_score: 100 }
    stream = { index: 0, codec_type: "audio", codec_name: "aac", channels: 2, channel_layout: "stereo", duration: "2.0",
               r_frame_rate: "0/0", avg_frame_rate: "0/0", disposition: { default: 1 }, tags: { handler_name: "Sound" }, extradata_size: 2, time_base: "1/44100" }
    chapter = { id: 0, time_base: "1/1000", start: 0, start_time: "0.000000", end: 1000, end_time: "1.000000", tags: { title: "Opening" } }

    answer = probed({ format:, streams: [ stream ], chapters: [ chapter ] }.to_json)

    expect(answer).to eq("format" => format.except(:filename, :probe_score).deep_stringify_keys,
                         "streams" => [ stream.except(:extradata_size, :time_base).deep_stringify_keys ],
                         "chapters" => [ chapter.slice(:start_time, :end_time, :tags).deep_stringify_keys ])
  end

  it "reads ffprobe's JSON when a key is repeated, as a WAV naming its title twice makes it" do
    answer = probed(%({"format":{"tags":{"title":"One","title":"Two"}},"streams":[]}))

    expect(answer["format"]["tags"]).to eq("title" => "Two")
  end

  it "answers unreadable input, not a crash, when ffprobe fails or says something that is not its JSON" do
    expect { probed({ format: {}, streams: [] }.to_json, success: false) }.to raise_error(HotCell::UnreadableInput)
    [ "not json", "[]", { format: [], streams: [] }.to_json, { format: {}, streams: [ 1 ] }.to_json ].each do |output|
      expect { probed(output) }.to raise_error(HotCell::UnreadableInput)
    end
  end

  def with_generated_tone
    skip "ffmpeg or ffprobe is not on this machine's PATH; the media cell's image carries it" unless %w[ffmpeg ffprobe].all? { system(it, "-version", out: File::NULL, err: File::NULL) }
    Dir.mktmpdir("media") do |directory|
      path = File.join(directory, "tone.m4a")
      system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "sine=duration=1", "-ac", "2", "-metadata", "title=Song", path, exception: true)
      File.open(path, "rb") { |file| yield HotCell::Input.new(file), directory }
    end
  end

  it "probes a real recording with the cell's own ffprobe run" do
    answer = with_generated_tone { |source| probe_operation.new.perform([ source ], []) }

    expect(answer["streams"]).to contain_exactly(include("codec_type" => "audio", "channels" => 2))
    expect(answer["format"]).to include("tags" => include("title" => "Song")).and(satisfy { (it.keys - StoredFilesMediaProbe::FORMAT_FIELDS).empty? })
  end

  it "probes a real video's chapters and average frame rate with the cell's own ffprobe run" do
    answer = with_generated_tone do |_tone, directory|
      chapters = File.join(directory, "chapters.txt")
      File.write(chapters, ";FFMETADATA1\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=500\ntitle=Opening\n")
      video = generated(directory, "chapters.mp4", "-f", "lavfi", "-i", "testsrc=duration=1:size=16x16:rate=10", "-i", chapters, "-map", "0", "-map_chapters", "1")
      File.open(video, "rb") { probe_operation.new.perform([ HotCell::Input.new(it) ], []) }
    end

    expect(answer["chapters"]).to match([ { "start_time" => "0.000000", "end_time" => "0.500000", "tags" => { "title" => "Opening" } } ])
    expect(answer["streams"]).to include(include("codec_type" => "video", "avg_frame_rate" => "10/1"))
  end

  it "takes no options" do
    expect { probed({ format: {}, streams: [] }.to_json, show_entries: "format") }.to raise_error(HotCell::UnreadableInput)
  end

  def ffmpeg_commands(options, success: true, commands: [], passes: [])
    instance = ffmpeg_operation.new
    tool_answering(instance, "", success:, commands:, passes:)
    source = instance_double(HotCell::Descriptor, fd_path: "/dev/fd/5", to_io: :source_io)
    output = instance_double(HotCell::Descriptor, fd_path: "/dev/fd/6", to_io: :output_io)
    instance.perform([ source ], [ output ], **options)
    commands
  end

  def ffmpeg_refusal(args)
    commands = []
    expect { ffmpeg_commands({ args: }, commands:) }.to raise_error(HotCell::UnreadableInput)
    commands
  end

  def ffmpeg_command(*args, format:)
    %W[ffmpeg -nostdin -hide_banner -loglevel error -protocol_whitelist file,pipe -format_whitelist #{media_demuxers} -codec_whitelist #{media_decoders} -threads 2 -i /dev/fd/5] +
      args + %W[-threads 2 -f #{format} -y /dev/fd/6]
  end

  def audio_cleaning_flags = %w[-map 0:a:0 -map_metadata -1 -map_chapters -1 -fflags +bitexact -c:a copy -movflags +faststart -t 1800]

  def video_cleaning_flags
    %w[-map 0:v:0 -map 0:a:0 -c:v libx264 -crf 23 -preset medium -pix_fmt yuv420p -vf scale=1280:720,fps=60 -c:a aac -b:a 160k -ac 2
       -dn -sn -map_metadata -1 -map_chapters -1 -fflags +bitexact -movflags +faststart -t 600]
  end

  it "runs audio cleaning's flags between the one input it supplies and the output, in the format the flags name" do
    passes = []
    commands = ffmpeg_commands({ args: [ *audio_cleaning_flags, "-f", "ipod" ] }, passes:)

    expect(commands).to eq([ ffmpeg_command(*audio_cleaning_flags, format: "ipod") ])
    expect(passes).to eq([ %i[source_io output_io] ])
  end

  it "runs video cleaning's flags" do
    commands = ffmpeg_commands({ args: [ "-f", "mp4", *video_cleaning_flags ] })

    expect(commands).to eq([ ffmpeg_command(*video_cleaning_flags, format: "mp4") ])
  end

  it "accepts a value that mentions a protocol's name inside its words" do
    expect(ffmpeg_commands({ args: [ "-metadata", "title=Profile: x", "-f", "mp4" ] }).size).to eq(1)
  end

  it "accepts each filter, format and switch cleaning may use" do
    filters = "zscale=t=linear:npl=100,format=gbrpf32le,tonemap=hable,scale=640:-2,fps=30,transpose=1,setsar=1,sidedata=mode=delete:type=CONTENT_LIGHT_LEVEL"

    expect(ffmpeg_commands({ args: [ "-vf", filters, "-an", "-vn", "-f", "mp4" ] }).size).to eq(1)
    %w[mp4 ipod mp3 webvtt image2 wav].each { |format| expect(ffmpeg_commands({ args: [ "-f", format ] }).size).to eq(1) }
  end

  it "accepts the PCM WAV that audio cleaning decodes to before it measures a recording" do
    args = %w[-map 0:a:0 -map_metadata -1 -map_chapters -1 -fflags +bitexact -ac 2 -c:a pcm_s16le -f wav]

    expect(ffmpeg_commands({ args: }).size).to eq(1)
  end

  {
    "an input of its own" => %w[-i x -f mp4],
    "a URL" => %w[-metadata comment=http://x -f mp4],
    "a concat list" => %w[-map concat:a|b -f mp4],
    "a path" => %w[-map ../x -f mp4],
    "a backslash" => [ "-metadata", "title=a\\b", "-f", "mp4" ],
    "a protocol without a slash" => %w[-map file:x -f mp4],
    "a protocol in capitals" => %w[-metadata comment=PIPE:1 -f mp4],
    "a subfile or data protocol" => %w[-map subfile:x -metadata comment=data:x -f mp4],
    "a protocol after an equals sign" => %w[-metadata x=file:y -f mp4],
    "a protocol after a comma" => %w[-metadata comment=a,subfile:x -f mp4],
    "a NUL byte" => [ "-metadata", "title=a\0b", "-f", "mp4" ],
    "a value that is a flag" => %w[-map -vf movie=x -f mp4],
    "a negative value that is not a number" => %w[-metadata -x -f mp4],
    "an input format" => %w[-f lavfi],
    "a filter that reads a file" => %w[-vf movie=x -f mp4],
    "a disallowed filter after an allowed one" => %w[-vf scale=1:1,movie=x -f mp4],
    "a quoted filter argument" => %w[-vf scale='1:1' -f mp4],
    "a double-quoted filter argument" => %w[-vf scale="1:1" -f mp4],
    "a second filter chain" => %w[-vf scale=1:1;movie=x -f mp4],
    "a filter label" => %w[-vf scale=1:1[x] -f mp4],
    "an unknown flag" => %w[-filter_complex x -f mp4],
    "a second output" => %w[-f mp4 out.mp4],
    "a flag with no value" => %w[-f mp4 -t],
    "no output format" => %w[-t 5],
    "two output formats" => %w[-f mp4 -f mp3]
  }.each do |refused, args|
    it "refuses #{refused} before running ffmpeg" do
      expect(ffmpeg_refusal(args)).to be_empty
    end
  end

  it "refuses args that are not an Array of Strings, and any option but args" do
    [ { args: "-t 5 -f mp4" }, { args: [ "-t", 5, "-f", "mp4" ] }, {}, { args: %w[-f mp4], format: "mp4" } ].each do |options|
      expect { ffmpeg_commands(options) }.to raise_error(HotCell::UnreadableInput)
    end
  end

  it "answers unreadable input when ffmpeg fails" do
    expect { ffmpeg_commands({ args: %w[-f mp4] }, success: false) }.to raise_error(HotCell::UnreadableInput)
  end

  it "cleans a real recording with the cell's own ffmpeg run, keeping none of its tags" do
    answer = with_generated_tone do |source, directory|
      File.open(File.join(directory, "cleaned"), "wb") do |cleaned|
        ffmpeg_operation.new.perform([ source ], [ HotCell::Output.new(cleaned) ], args: [ *audio_cleaning_flags, "-f", "ipod" ])
      end
      File.open(File.join(directory, "cleaned"), "rb") { |cleaned| probe_operation.new.perform([ HotCell::Input.new(cleaned) ], []) }
    end

    expect(answer["streams"]).to contain_exactly(include("codec_name" => "aac"))
    expect(answer["format"]["tags"].to_h.values).not_to include("Song")
  end

  def generated(directory, name, *arguments)
    File.join(directory, name).tap { system("ffmpeg", "-v", "error", *arguments, it, exception: true) }
  end

  # Each file names the demuxer or decoder plain ffprobe opens it with, which the cell's allowlists leave out.
  def inputs_outside_the_allowlists
    with_generated_tone do |_tone, directory|
      playlist = File.join(directory, "list.m3u8")
      File.write(playlist, "#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXTINF:1,\n#{File.join(directory, "tone.m4a")}\n#EXT-X-ENDLIST\n")
      list = File.join(directory, "list.ffconcat")
      File.write(list, "ffconcat version 1.0\nfile tone.m4a\n")
      drawing = File.join(directory, "drawing.svg")
      File.write(drawing, %(<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"/>))
      still = generated(directory, "still.jpg", "-f", "lavfi", "-i", "testsrc=size=16x16", "-frames:v", "1")
      lossless = generated(directory, "lossless.mkv", "-f", "lavfi", "-i", "testsrc=duration=1:size=16x16:rate=5", "-c:v", "ffv1")
      yield({ "hls" => playlist, "concat" => list, "svg_pipe" => drawing, "jpeg_pipe" => still, "ffv1" => lossless }, directory)
    end
  end

  it "refuses an HLS playlist, a concat list, an SVG, a still image and an FFV1 video in both operations, though plain ffprobe opens each" do
    inputs_outside_the_allowlists do |inputs, directory|
      inputs.each do |opened_with, path|
        plain, = Open3.capture2("ffprobe", "-v", "error", "-show_entries", "format=format_name:stream=codec_name", "-of", "csv=p=0", path)
        written = File.join(directory, "cleaned-#{opened_with}")

        expect(plain.split).to include(opened_with)
        expect { File.open(path, "rb") { probe_operation.new.perform([ HotCell::Input.new(it) ], []) } }.to raise_error(HotCell::UnreadableInput)
        expect do
          File.open(path, "rb") do |source|
            File.open(written, "wb") { ffmpeg_operation.new.perform([ HotCell::Input.new(source) ], [ HotCell::Output.new(it) ], args: [ *audio_cleaning_flags, "-f", "ipod" ]) }
          end
        end.to raise_error(HotCell::UnreadableInput)
        expect(File.size(written)).to eq(0)
      end
    end
  end

  def probed_and_cleaned(path, args)
    cleaned = "#{path}.cleaned"
    probe = File.open(path, "rb") { probe_operation.new.perform([ HotCell::Input.new(it) ], []) }
    File.open(path, "rb") { |source| File.open(cleaned, "wb") { ffmpeg_operation.new.perform([ HotCell::Input.new(source) ], [ HotCell::Output.new(it) ], args:) } }
    [ probe, File.open(cleaned, "rb") { probe_operation.new.perform([ HotCell::Input.new(it) ], []) } ]
  end

  it "probes and cleans a recording with JPEG or PNG cover art, whose decoder ffprobe must open or refuse the whole file" do
    answers = with_generated_tone do |_tone, directory|
      %w[jpg png].map do |extension|
        cover = generated(directory, "cover.#{extension}", "-f", "lavfi", "-i", "testsrc=size=16x16", "-frames:v", "1")
        art = generated(directory, "art-#{extension}.m4a", "-i", File.join(directory, "tone.m4a"), "-i", cover, "-map", "0", "-map", "1", "-c", "copy", "-disposition:v", "attached_pic")
        probed_and_cleaned(art, [ *audio_cleaning_flags, "-f", "ipod" ])
      end
    end

    expect(answers.map { |probe, _| probe["streams"].map { it["codec_name"] } }).to eq([ %w[aac mjpeg], %w[aac png] ])
    expect(answers.map { |_, cleaned| cleaned["streams"].map { it["codec_name"] } }).to eq([ %w[aac], %w[aac] ])
  end

  it "probes and cleans an H.264 video with video cleaning's flags" do
    probe, cleaned = with_generated_tone do |_tone, directory|
      video = generated(directory, "video.mp4", "-f", "lavfi", "-i", "testsrc=duration=1:size=64x64:rate=10", "-i", File.join(directory, "tone.m4a"),
                        "-c:v", "libx264", "-c:a", "aac", "-shortest")
      probed_and_cleaned(video, [ *video_cleaning_flags, "-f", "mp4" ])
    end

    expect(probe["streams"].map { it["codec_name"] }).to eq(%w[h264 aac])
    expect(cleaned["streams"]).to match([ include("codec_name" => "h264", "width" => 1280, "height" => 720), include("codec_name" => "aac") ])
  end

  it "takes one PNG frame a second into a video, the poster's seek" do
    poster = with_generated_tone do |_tone, directory|
      video = generated(directory, "video.mp4", "-f", "lavfi", "-i", "testsrc=duration=2:size=16x16:rate=10", "-c:v", "libx264")
      File.open(video, "rb") do |source|
        File.open(File.join(directory, "poster"), "wb") { ffmpeg_operation.new.perform([ HotCell::Input.new(source) ], [ HotCell::Output.new(it) ], args: %w[-frames:v 1 -c:v png -f image2], seek: 1) }
      end
      File.binread(File.join(directory, "poster"))
    end

    expect(Marcel::MimeType.for(StringIO.new(poster))).to eq("image/png")
  end

  it "seeks before the input when it is given a seek, and takes it from its own option, never from args" do
    commands = ffmpeg_commands({ args: %w[-frames:v 1 -f image2], seek: 12 })

    expect(commands.sole.each_cons(2).to_a).to include(%w[-ss 12.000], %w[12.000 -i])
    expect { ffmpeg_commands({ args: %w[-frames:v 1 -f image2], seek: -1 }) }.to raise_error(HotCell::UnreadableInput)
    expect { ffmpeg_commands({ args: %w[-frames:v 1 -f image2], seek: "5" }) }.to raise_error(HotCell::UnreadableInput)
    expect { ffmpeg_commands({ args: %w[-frames:v 1 -f image2], other: 1 }) }.to raise_error(HotCell::UnreadableInput)
  end

  it "takes the frame a late input seek names, not the first one" do
    pixel = with_generated_tone do |_tone, directory|
      video = generated(directory, "video.mp4", "-f", "lavfi", "-i", "color=red:size=16x16:rate=10:duration=1", "-f", "lavfi", "-i", "color=blue:size=16x16:rate=10:duration=1",
                        "-filter_complex", "[0:v][1:v]concat=n=2:v=1[out]", "-map", "[out]", "-c:v", "libx264", "-pix_fmt", "yuv444p", "-crf", "0")
      File.open(video, "rb") do |source|
        File.open(File.join(directory, "poster"), "wb") { ffmpeg_operation.new.perform([ HotCell::Input.new(source) ], [ HotCell::Output.new(it) ], args: %w[-frames:v 1 -c:v png -f image2], seek: 1.5) }
      end
      Vips::Image.new_from_file(File.join(directory, "poster")).getpoint(0, 0)
    end

    expect(pixel.first(3).map(&:round)).to eq([ 0, 0, 255 ])
  end

  it "accepts the bit rate cap video cleaning encodes under" do
    expect(ffmpeg_commands({ args: %w[-maxrate 6M -bufsize 12M -f mp4] }).size).to eq(1)
  end

  def leftovers_read(output, success: true, commands: [], **options)
    instance = leftovers_operation.new
    tool_answering(instance, output, success:, commands:)
    File.open(Rails.root.join("spec/fixtures/files/stored_files/details.jpg"), "rb") do |file|
      instance.perform([ instance_double(HotCell::Descriptor, fd_path: file.path, to_io: file) ], [], **options)
    end
  end

  it "reads what cleaning must take out with exiftool's grouped JSON, every copy and unknown tag included, on the input's own descriptor" do
    commands = []

    leftovers_read([ { SourceFile: "x", "File:MIMEType": "video/mp4" } ].to_json, commands:)

    expect(commands).to eq([ [ "exiftool", "-j", "-n", "-a", "-G1", "-u", "-GPS*", "-Location*", "-*Make", "-*Model", "-Software", "-Encoder", "-Author", "-Artist",
                               "-Creator", "-Title", "-Comment", "-SoftwareVersion", "-CreatorTool", "-*Serial*", "-ContentIdentifier", "-DisplayName",
                               "-Description", "-Copyright", "-MIMEType", "-Error", "-Warning", Rails.root.join("spec/fixtures/files/stored_files/details.jpg").to_s ] ])
  end

  it "answers every tag exiftool found but the file's name, so the app judges each" do
    answer = leftovers_read([ { SourceFile: "/dev/fd/5", "File:MIMEType": "video/mp4", "Keys:Make": "Planted" } ].to_json)

    expect(answer).to eq("File:MIMEType" => "video/mp4", "Keys:Make" => "Planted")
  end

  it "answers unreadable input when exiftool fails, says something that is not its JSON, answers no object, or names a tag twice" do
    expect { leftovers_read("[{}]", success: false) }.to raise_error(HotCell::UnreadableInput)
    [ "not json", "[]", "[1]", %([{"Keys:Encoder":"Lavf","Keys:Encoder":"Planted"}]) ].each do |output|
      expect { leftovers_read(output) }.to raise_error(HotCell::UnreadableInput)
    end
  end

  it "reads what a leftover read takes and no options" do
    expect { leftovers_read("[{}]", tags: "all") }.to raise_error(HotCell::UnreadableInput)
  end

  it "reads a real recording's own title with the cell's own exiftool run" do
    skip "exiftool is not on this machine's PATH; the media cell's image carries it" unless system("exiftool", "-ver", out: File::NULL, err: File::NULL)

    answer = with_generated_tone { |source| leftovers_operation.new.perform([ source ], []) }

    expect(answer).to include("File:MIMEType" => "audio/mp4", "ItemList:Title" => "Song")
  end

  def media_dockerfile = Rails.root.join("hotcell/media/Dockerfile").read

  it "builds an image that holds ffmpeg and exiftool, checks both, and copies only the media cell's own code" do
    dockerfile = media_dockerfile
    installed = dockerfile.scan(/apt-get install -y --no-install-recommends ([^&]+)&&/).flatten.flat_map(&:split)

    expect(installed).to contain_exactly("ffmpeg", "libimage-exiftool-perl")
    expect(dockerfile).to include("ffmpeg -version", "exiftool -ver", "-h encoder=libx264 | grep -q '^Encoder libx264 '", "-h encoder=aac | grep -q '^Encoder aac '",
                                  "-h filter=zscale | grep -q '^Filter zscale'")
    expect(dockerfile.scan(/^COPY .*/)).to eq([ "COPY --chown=hotcell:hotcell Gemfile* ./", "COPY media/config.rb /hotcell/config.rb",
                                                "COPY media/operations/ /hotcell/operations/" ])
  end

  it "keeps the image cell's Ruby, patch layer, user, read-only tree and stripped setuid bits" do
    image_cell = Rails.root.join("hotcell/Dockerfile").read
    hardening = [ /^ARG RUBY_VERSION=.*/, /^RUN apt-get update && apt-get upgrade .*/, /^RUN groupadd .*\n.*/, /^RUN chown -R root:root .*/, /^RUN find \/ .*/ ]

    hardening.each { |line| expect(media_dockerfile).to include(image_cell[line]) }
    expect(media_dockerfile.scan(/^USER .*/).last).to eq("USER hotcell")
  end
end
