require "rails_helper"
require Rails.root.join("hotcell/media/operations/stored_files_media_command.rb").to_s

# Where ffmpeg and ffprobe run: the media cell when it is on, a bounded child where it is off outside production, nowhere in production.
RSpec.describe StoredFile::MediaTools do
  def refusal
    yield
  rescue StoredFile::Cleaning::Refused => error
    error
  end

  def with_tools(scripts)
    saved = ENV.fetch("PATH")
    Dir.mktmpdir("tools") do |directory|
      scripts.each { |name, body| File.write(File.join(directory, name), "#!/bin/sh\n#{body}\n", perm: 0o755) }
      ENV["PATH"] = directory
      yield directory
    end
  ensure
    ENV["PATH"] = saved
  end

  def process_gone?(pid)
    state = IO.popen([ "ps", "-o", "stat=", "-p", pid.to_s ], err: File::NULL, &:read).strip
    state.empty? || state.start_with?("Z")
  end

  def blank_file(directory, name) = File.join(directory, name).tap { File.write(it, "x") }

  def clean_with_failing_cell(error_class, cause: nil)
    failure = HotCell::Failure.new(code: "unreadable", cause:)
    allow(StoredFiles::HotCell::Media::Ffmpeg).to receive(:enabled?).and_return(true)
    allow(StoredFiles::HotCell::Media::Ffmpeg).to receive(:perform_in_hotcell).and_raise(HotCell::Failure::Exception.wrap(error_class.new("unreadable"), failure))
    Dir.mktmpdir("clean") { |directory| yield blank_file(directory, "in.mp3"), File.join(directory, "out.m4a") }
  end

  describe "in production with the cell off" do
    it "refuses a probe and a clean as media_cell_off, and starts no process" do
      allow(Rails.env).to receive(:production?).and_return(true)
      allow(Open3).to receive(:popen3)
      allow(Open3).to receive(:capture3)

      reasons = [ -> { described_class.probe("/in.mp3") }, -> { described_class.ffmpeg("/in.mp3", "/out.m4a", %w[-f ipod]) } ].map { refusal(&it)&.reason }

      expect(reasons).to eq(%i[media_cell_off media_cell_off])
      expect(Open3).not_to have_received(:popen3)
      expect(Open3).not_to have_received(:capture3)
    end

    it "is not available, and is available once the cell is on" do
      allow(Rails.env).to receive(:production?).and_return(true)
      off = described_class.available?
      allow(StoredFiles::HotCell::Media::Probe).to receive(:enabled?).and_return(true)

      expect([ off, described_class.available? ]).to eq([ false, true ])
    end

    it "cannot tonemap, and starts no process to find out" do
      allow(Rails.env).to receive(:production?).and_return(true)
      allow(Open3).to receive(:popen3)

      tonemapping = described_class.tonemapping?

      expect(tonemapping).to be(false)
      expect(Open3).not_to have_received(:popen3)
    end
  end

  describe "with the cell on" do
    it "hands the cell the opened files and the args, and returns its answer" do
      answer = { "format" => { "format_name" => "mp3" }, "streams" => [] }
      allow(StoredFiles::HotCell::Media::Probe).to receive(:enabled?).and_return(true)
      allow(StoredFiles::HotCell::Media::Probe).to receive(:perform_in_hotcell).and_return(answer)
      allow(StoredFiles::HotCell::Media::Ffmpeg).to receive(:enabled?).and_return(true)
      allow(StoredFiles::HotCell::Media::Ffmpeg).to receive(:perform_in_hotcell).and_return({})
      allow(Open3).to receive(:popen3)

      probed = with_tools({}) do |directory|
        source = blank_file(directory, "in.mp3")
        described_class.ffmpeg(source, File.join(directory, "out.m4a"), %w[-f ipod -ac 2])
        described_class.probe(source)
      end

      expect(probed).to eq(answer)
      expect(StoredFiles::HotCell::Media::Probe).to have_received(:perform_in_hotcell).with([ an_instance_of(File) ], [])
      expect(StoredFiles::HotCell::Media::Ffmpeg).to have_received(:perform_in_hotcell)
        .with([ an_instance_of(File) ], [ an_instance_of(File) ], { args: %w[-f ipod -ac 2] })
      expect(Open3).not_to have_received(:popen3)
    end

    it "hands the cell a seek as its own option, and none when there is none" do
      allow(StoredFiles::HotCell::Media::Ffmpeg).to receive(:enabled?).and_return(true)
      allow(StoredFiles::HotCell::Media::Ffmpeg).to receive(:perform_in_hotcell).and_return({})

      with_tools({}) do |directory|
        source = blank_file(directory, "in.mp4")
        described_class.ffmpeg(source, File.join(directory, "a.png"), %w[-f image2], seek: 7)
        described_class.ffmpeg(source, File.join(directory, "b.png"), %w[-f image2])
      end

      expect(StoredFiles::HotCell::Media::Ffmpeg).to have_received(:perform_in_hotcell).with(anything, anything, { args: %w[-f image2], seek: 7 })
      expect(StoredFiles::HotCell::Media::Ffmpeg).to have_received(:perform_in_hotcell).with(anything, anything, { args: %w[-f image2] })
    end

    it "refuses as not_allowed what the cell found unreadable" do
      reason = clean_with_failing_cell(HotCell::PermanentFailure) { |source, output| refusal { described_class.ffmpeg(source, output, %w[-f ipod]) }.reason }

      expect(reason).to eq(:not_allowed)
    end

    it "refuses as too_large, flagged as a deadline, what the cell stopped at its deadline" do
      error = clean_with_failing_cell(HotCell::TransientFailure, cause: HotCell::Codes::DEADLINE) { |source, output| refusal { described_class.ffmpeg(source, output, %w[-f ipod]) } }

      expect([ error.reason, error.deadline? ]).to eq([ :too_large, true ])
    end

    it "lets a cell that could not answer raise, so the job retries" do
      expect do
        clean_with_failing_cell(HotCell::TransientFailure, cause: "unavailable") { |source, output| described_class.ffmpeg(source, output, %w[-f ipod]) }
      end.to raise_error(HotCell::TransientFailure)
    end

    it "tonemaps, as the cell's ffmpeg carries zimg, and starts no process to find out" do
      allow(StoredFiles::HotCell::Media::Ffmpeg).to receive(:enabled?).and_return(true)
      allow(Open3).to receive(:popen3)

      tonemapping = with_tools({}) { described_class.tonemapping? }

      expect(tonemapping).to be(true)
      expect(Open3).not_to have_received(:popen3)
    end
  end

  describe "with the cell off, outside production" do
    it "refuses as media_tool_missing when the binary is not on the PATH" do
      error = with_tools({}) { |directory| refusal { described_class.probe(blank_file(directory, "in.mp3")) } }

      expect(error.reason).to eq(:media_tool_missing)
    end

    it "tonemaps only with an ffmpeg that lists zscale, asking each ffmpeg once" do
      counted = %(echo asked >> "${0%/*}/asked")
      with_zscale = "#{counted}\necho ' .SC zscale            V->V       Apply resizing.'"
      without = "#{counted}\necho ' .S. tonemap           V->V       Conversion.'"

      answers = [ with_zscale, without ].map do |script|
        with_tools("ffmpeg" => script) { |directory| [ described_class.tonemapping?, described_class.tonemapping?, File.readlines(File.join(directory, "asked")).size ] }
      end
      missing = with_tools({}) { described_class.tonemapping? }

      expect(answers).to eq([ [ true, true, 1 ], [ false, false, 1 ] ])
      expect(missing).to be(false)
    end

    it "asks a local ffmpeg again after a run that failed, rather than keep that as its answer" do
      fails_first = %(test -f "${0%/*}/failed" || { : > "${0%/*}/failed"; exit 1; }\necho ' .SC zscale            V->V       Apply resizing.')

      answers = with_tools("ffmpeg" => fails_first) { [ described_class.tonemapping?, described_class.tonemapping? ] }

      expect(answers).to eq([ false, true ])
    end

    it "is available only when both binaries are on the PATH" do
      none = with_tools({}) { described_class.available? }
      one = with_tools("ffmpeg" => "exit 0") { described_class.available? }
      both = with_tools("ffmpeg" => "exit 0", "ffprobe" => "exit 0") { described_class.available? }

      expect([ none, one, both ]).to eq([ false, false, true ])
    end

    it "refuses an input, a URL or a second format exactly as the cell does, starting no process" do
      allow(Open3).to receive(:popen3)
      attempts = [ %w[-f mp4 -i /etc/passwd], %w[-f mp4 -metadata title=file:x], %w[-f mp4 -f ipod], %w[-f mp4 -vf movie=x], %w[-f flv] ]

      reasons = with_tools("ffmpeg" => "exit 0", "ffprobe" => "exit 0") do |directory|
        attempts.map { |args| refusal { described_class.ffmpeg(blank_file(directory, "in.mp3"), File.join(directory, "out.mp4"), args) }&.reason }
      end

      expect(reasons).to all(eq(:not_allowed))
      expect(Open3).not_to have_received(:popen3)
    end

    it "runs ffprobe with no environment of ours, and keeps only the fields cleaning reads" do
      ENV["MEDIA_TOOLS_SPEC_SECRET"] = "leaked"
      script = %q(printf '{"format":{"format_name":"%s","filename":"x"},"streams":[{"index":0,"junk":1}]}' "${MEDIA_TOOLS_SPEC_SECRET:-clean}")

      answer = with_tools("ffprobe" => script) { |directory| described_class.probe(blank_file(directory, "in.mp3")) }

      expect(answer).to eq("format" => { "format_name" => "clean" }, "streams" => [ { "index" => 0 } ])
    ensure
      ENV.delete("MEDIA_TOOLS_SPEC_SECRET")
    end

    it "gives ffprobe and ffmpeg the same whitelists the cell does, then the file" do
      script = %q(printf '%s\n' "$@" > "$(dirname "$0")/argv"; printf '{"format":{},"streams":[]}')
      command = StoredFilesMediaCommand

      argv = with_tools("ffprobe" => script, "ffmpeg" => script) do |directory|
        source = blank_file(directory, "in.mp3")
        described_class.probe(source)
        probed = File.read(File.join(directory, "argv")).lines(chomp: true)
        described_class.ffmpeg(source, File.join(directory, "out.m4a"), %w[-f ipod -ac 2])
        [ probed, File.read(File.join(directory, "argv")).lines(chomp: true), source ]
      end

      expect(argv[0]).to eq(command.probe(argv[2]))
      expect(argv[1]).to eq(command.ffmpeg(argv[2], argv[1].last, %w[-f ipod -ac 2]))
    end

    it "puts a seek before the input, exactly as the cell's command does" do
      script = %q(printf '%s\n' "$@" > "$(dirname "$0")/argv")

      argv = with_tools("ffmpeg" => script) do |directory|
        described_class.ffmpeg(blank_file(directory, "in.mp4"), File.join(directory, "out.png"), %w[-f image2], seek: 7)
        [ File.read(File.join(directory, "argv")).lines(chomp: true), File.join(directory, "in.mp4"), File.join(directory, "out.png") ]
      end

      expect(argv[0]).to eq(StoredFilesMediaCommand.ffmpeg(argv[1], argv[2], %w[-f image2], seek: 7))
      expect(argv[0].each_cons(3).to_a).to include([ "-ss", "7.000", "-i" ])
    end

    it "reads ffprobe's JSON when a key is repeated, as a WAV naming its title twice makes it" do
      script = %q(printf '{"format":{"tags":{"title":"One","title":"Two"}},"streams":[]}')

      answer = with_tools("ffprobe" => script) { |directory| described_class.probe(blank_file(directory, "in.wav")) }

      expect(answer["format"]["tags"]).to eq("title" => "Two")
    end

    it "refuses as too_large, as the cell's file-size limit does, a tool the system stops for writing too much" do
      stub_const("StoredFile::MediaTools::FILE_SIZE", 1024)
      script = %q(for last; do :; done; exec head -c 100000 /dev/zero > "$last")

      reason = with_tools("ffmpeg" => script) do |directory|
        refusal { described_class.ffmpeg(blank_file(directory, "in.wav"), File.join(directory, "out.m4a"), %w[-f ipod]) }.reason
      end

      expect(reason).to eq(:too_large)
    end

    it "refuses as not_allowed a tool that exits with a failure or prints no JSON" do
      failing = with_tools("ffprobe" => "exit 1") { |directory| refusal { described_class.probe(blank_file(directory, "in.mp3")) }.reason }
      garbled = with_tools("ffprobe" => "echo nonsense") { |directory| refusal { described_class.probe(blank_file(directory, "in.mp3")) }.reason }

      expect([ failing, garbled ]).to eq(%i[not_allowed not_allowed])
    end

    it "kills the tool and its children at the deadline and refuses as too_large, flagged" do
      stub_const("StoredFile::MediaTools::DEADLINE", 1)

      error, child = with_tools("ffmpeg" => %q(sleep 30 & echo $! > "$(dirname "$0")/child"; wait)) do |directory|
        [ refusal { described_class.ffmpeg(blank_file(directory, "in.mp3"), File.join(directory, "out.m4a"), %w[-f ipod]) }, File.read(File.join(directory, "child")).to_i ]
      end

      expect([ error.reason, error.deadline? ]).to eq([ :too_large, true ])
      expect(20.times.any? { process_gone?(child) || (sleep(0.1) && false) }).to be(true)
    end

    it "stops a local run at the deadlines the cell's operations have" do
      source = Rails.root.join("hotcell/media/operations/stored_files_media.rb").read
      cell = %w[StoredFilesMediaProbe StoredFilesMediaFfmpeg].map { |name| source[/#{name}.*?limits deadline: (\d+)/m, 1].to_i }

      expect([ described_class::PROBE_DEADLINE, described_class::DEADLINE ]).to eq(cell)
    end

    it "keeps no more than the read limit of a noisy tool's output, and still succeeds when it exits 0" do
      stub_const("StoredFile::MediaTools::READ_LIMIT", 1024)
      drained = []
      allow(described_class).to receive(:drain).and_wrap_original { |original, *arguments| original.call(*arguments).tap { drained << it } }

      result = with_tools("ffmpeg" => "head -c 5000000 /dev/zero | tr '\\0' x 1>&2; head -c 5000000 /dev/zero | tr '\\0' y") do |directory|
        described_class.ffmpeg(blank_file(directory, "in.mp3"), File.join(directory, "out.m4a"), %w[-f ipod])
      end

      expect(result).to be_nil
      expect(drained.map { it.value.bytesize }.max).to be <= 1024
    end

    it "ends a tool that prints forever at the deadline, without holding its output" do
      stub_const("StoredFile::MediaTools::DEADLINE", 2)

      error = with_tools("ffmpeg" => "yes flood 1>&2") do |directory|
        refusal { described_class.ffmpeg(blank_file(directory, "in.mp3"), File.join(directory, "out.m4a"), %w[-f ipod]) }
      end

      expect([ error.reason, error.deadline? ]).to eq([ :too_large, true ])
    end

    it "refuses a probe whose output is longer than the read limit, as the cut report no longer parses" do
      script = %q(printf '{"format":{"tags":{"t":"'; head -c 1100000 /dev/zero | tr '\\0' a; printf '"}},"streams":[]}')

      reason = with_tools("ffprobe" => script) { |directory| refusal { described_class.probe(blank_file(directory, "in.mp3")) }.reason }

      expect(reason).to eq(:not_allowed)
    end

    it "looks for the binary before it reads the command file" do
      Dir.mktmpdir("command") do |directory|
        marker = File.join(directory, "loaded")
        command = File.join(directory, "command.rb")
        File.write(command, "File.write(#{marker.inspect}, 'x')")
        allow(Rails.root).to receive(:join).and_call_original
        allow(Rails.root).to receive(:join).with(described_class::COMMAND).and_return(Pathname.new(command))

        reason = with_tools({}) { |tools| refusal { described_class.probe(blank_file(tools, "in.mp3")) }.reason }

        expect([ reason, File.exist?(marker) ]).to eq([ :media_tool_missing, false ])
      end
    end

    it "gives the child the cell's open-file and memory limits" do
      script = %q(printf '{"format":{"format_name":"%s %s"},"streams":[]}' "$(ulimit -n)" "$(ulimit -d)")

      answer = with_tools("ffprobe" => script) { |directory| described_class.probe(blank_file(directory, "in.mp3")) }
      files, memory = answer.dig("format", "format_name").split

      expect(files).to eq("64")
      expect(memory).to eq("2097152") if RUBY_PLATFORM.include?("linux")
    end

    it "stops a local probe at the cell probe's deadline, not ffmpeg's" do
      stub_const("StoredFile::MediaTools::PROBE_DEADLINE", 1)
      stub_const("StoredFile::MediaTools::DEADLINE", 300)

      error = with_tools("ffprobe" => "sleep 30") { |directory| refusal { described_class.probe(blank_file(directory, "in.mp3")) } }

      expect([ error.reason, error.deadline? ]).to eq([ :too_large, true ])
    end

    it "refuses as media_tool_missing when the cell's command file is not in the build" do
      allow(Rails.root).to receive(:join).and_call_original
      allow(Rails.root).to receive(:join).with(described_class::COMMAND).and_return(Pathname.new("/nonexistent/command.rb"))

      reason = with_tools("ffprobe" => "exit 0") { |directory| refusal { described_class.probe(blank_file(directory, "in.mp3")) }.reason }

      expect(reason).to eq(:media_tool_missing)
    end

    it "refuses as not_allowed an ffmpeg that exits with a failure" do
      reason = with_tools("ffmpeg" => "exit 1") do |directory|
        refusal { described_class.ffmpeg(blank_file(directory, "in.mp3"), File.join(directory, "out.m4a"), %w[-f ipod]) }.reason
      end

      expect(reason).to eq(:not_allowed)
    end

    it "reads a real recording's duration", skip: ("ffmpeg is not on this machine's PATH" unless %w[ffmpeg ffprobe].all? { |tool| system(tool, "-version", out: File::NULL, err: File::NULL) }) do
      Dir.mktmpdir("tone") do |directory|
        tone = File.join(directory, "tone.wav")
        system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "sine=frequency=440:duration=1", tone, exception: true)

        answer = described_class.probe(tone)

        expect(answer.dig("format", "duration").to_f).to be_within(0.2).of(1.0)
        expect(answer["streams"].first).to include("codec_type" => "audio")
      end
    end
  end
end
