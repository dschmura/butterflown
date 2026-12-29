require "rails_helper"

RSpec.describe MediaToolReplay do
  def file_holding(bytes, name: "clip.mp4")
    File.join(Dir.mktmpdir("replay", @directory), name).tap { File.binwrite(it, bytes) }
  end

  # Answers a number that goes up each time the tool really runs.
  def counted_run(replay, command, output: nil)
    @runs ||= 0
    replay.fetch(command, output:) do
      File.binwrite(output, "written by run #{@runs + 1}") if output
      "answer #{@runs += 1}"
    end
  end

  around { |example| Dir.mktmpdir("media_tool_replay") { |directory| @directory = directory and example.run } }

  it "answers a repeated command from the first run, wherever the same bytes now sit" do
    replay = described_class.new

    answers = Array.new(2) { counted_run(replay, [ "ffprobe", "-v", file_holding("same") ]) }

    expect(answers).to eq([ "answer 1", "answer 1" ])
  end

  it "writes the first run's output file again" do
    replay = described_class.new
    outputs = Array.new(2) { file_holding("", name: "cleaned.mp4") }

    outputs.each { |output| counted_run(replay, [ "ffmpeg", file_holding("same"), output ], output:) }

    expect(outputs.map { File.binread(it) }).to eq([ "written by run 1", "written by run 1" ])
  end

  it "runs the tool again when the file's bytes, its extension or an argument differ" do
    replay = described_class.new
    commands = [
      [ "ffprobe", "-v", file_holding("same") ],
      [ "ffprobe", "-v", file_holding("other") ],
      [ "ffprobe", "-v", file_holding("same", name: "clip.mov") ],
      [ "ffprobe", "-q", file_holding("same") ]
    ]

    answers = commands.map { counted_run(replay, it) }

    expect(answers.uniq.size).to eq(4)
  end

  it "keeps no answer from a run that failed or answered nothing" do
    replay = described_class.new
    command = [ "ffprobe", file_holding("same") ]

    expect { replay.fetch(command) { raise "killed" } }.to raise_error("killed")
    replay.fetch(command) { nil }

    expect(counted_run(replay, command)).to eq("answer 1")
  end

  it "hands out copies, so changing one answer leaves the next alone" do
    replay = described_class.new
    command = [ "ffprobe", file_holding("same") ]

    counted_run(replay, command) << " changed"

    expect(counted_run(replay, command)).to eq("answer 1")
  end

  describe "an example tagged replay_media_tools", :replay_media_tools, media_tools: %w[ffmpeg ffprobe exiftool] do
    include StoredFileFixtures

    # Bytes no other example has asked about, so the first run is real.
    def new_photo = file_holding(fixture_bytes("gps.jpg") + SecureRandom.hex, name: "photo.jpg")

    def new_sound
      file_holding("", name: "tone.wav").tap do |path|
        system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "sine=frequency=#{rand(200..9_000)}:duration=0.1", path, exception: true)
      end
    end

    it "starts ffprobe, ffmpeg and exiftool once for the same work" do
      sound, photo = new_sound, new_photo
      outputs = Array.new(2) { file_holding("", name: "cleaned.wav") }
      allow(Open3).to receive(:popen3).and_call_original

      reports = Array.new(2) { StoredFile::MediaTools.probe(sound) }
      outputs.each { StoredFile::MediaTools.ffmpeg(sound, it, %w[-map 0:a:0 -c:a pcm_s16le -f wav]) }
      leftovers = Array.new(2) { StoredFile::Details.leftovers(photo) }

      expect(Open3).to have_received(:popen3).exactly(3).times
      expect(reports.uniq.sole["streams"].sole).to include("codec_type" => "audio")
      expect(outputs.map { File.binread(it) }.uniq.sole).to start_with("RIFF")
      expect(leftovers.uniq.sole).to be_present
    end

    it "still finds a tool missing after it has answered" do
      photo = new_photo
      StoredFile::Details.leftovers(photo)
      stub_const("StoredFile::Details::EXIFTOOL", File.join(@directory, "exiftool"))

      expect { StoredFile::Details.leftovers(photo) }.to raise_error(StoredFile::Cleaning::Refused) { expect(it.reason).to eq(:media_tool_missing) }
    end
  end
end
