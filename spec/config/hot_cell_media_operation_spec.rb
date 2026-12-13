require "rails_helper"
require "hot_cell/server"

# The media cell's operations, run in this process; ffprobe's and ffmpeg's runs are stubbed at the tool boundary.
RSpec.describe "The media cell's operations" do
  def media_operations
    require Rails.root.join("hotcell/media/operations/stored_files_media.rb").to_s
    [ StoredFilesMediaProbe ]
  end

  def probe_operation = media_operations.first

  def media_cell_configuration
    configured = nil
    allow(HotCell).to receive(:limits) { |**options| configured = HotCell::Configuration.new(**options) }
    load Rails.root.join("hotcell/media/config.rb").to_s
    configured
  end

  def tool_answering(instance, output, success: true)
    commands = []
    status = instance_double(Process::Status, success?: success, exitstatus: success ? 0 : 1)
    allow(instance).to receive(:run_tool) { |*command, **| commands << command && HotCell::Operation::ToolResult.new(status, output, "") }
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

  it "probes with ffprobe's JSON of the format and streams, on the input's own descriptor" do
    instance = probe_operation.new
    commands = tool_answering(instance, { format: {}, streams: [] }.to_json)

    File.open(Rails.root.join("spec/fixtures/files/stored_files/details.jpg"), "rb") do |file|
      instance.perform([ instance_double(HotCell::Descriptor, fd_path: file.path, to_io: file) ], [])
    end

    expect(commands.first).to eq([ "ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", Rails.root.join("spec/fixtures/files/stored_files/details.jpg").to_s ])
  end

  it "answers only the format and stream fields cleaning reads" do
    format = { format_name: "mov,mp4", duration: "2.0", bit_rate: "128000", tags: { title: "Song" }, filename: "/dev/fd/5", probe_score: 100 }
    stream = { index: 0, codec_type: "audio", codec_name: "aac", channels: 2, channel_layout: "stereo", duration: "2.0",
               r_frame_rate: "0/0", disposition: { default: 1 }, tags: { handler_name: "Sound" }, extradata_size: 2, time_base: "1/44100" }

    answer = probed({ format:, streams: [ stream ] }.to_json)

    expect(answer).to eq("format" => format.except(:filename, :probe_score).deep_stringify_keys,
                         "streams" => [ stream.except(:extradata_size, :time_base).deep_stringify_keys ])
  end

  it "answers unreadable input, not a crash, when ffprobe fails or says something that is not its JSON" do
    expect { probed("", success: false) }.to raise_error(HotCell::UnreadableInput)
    [ "not json", "[]", { format: [], streams: [] }.to_json, { format: {}, streams: [ 1 ] }.to_json ].each do |output|
      expect { probed(output) }.to raise_error(HotCell::UnreadableInput)
    end
  end

  def with_generated_tone(extension = "m4a")
    skip "ffmpeg is not on this machine's PATH; the media cell's image carries it" unless system("ffmpeg", "-version", out: File::NULL, err: File::NULL)
    Dir.mktmpdir("media") do |directory|
      path = File.join(directory, "tone.#{extension}")
      system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "sine=duration=1", "-ac", "2", "-metadata", "title=Song", path, exception: true)
      File.open(path, "rb") { |file| yield HotCell::Input.new(file), directory }
    end
  end

  it "probes a real recording with the cell's own ffprobe run" do
    answer = with_generated_tone { |source| probe_operation.new.perform([ source ], []) }

    expect(answer["streams"]).to contain_exactly(include("codec_type" => "audio", "channels" => 2))
    expect(answer["format"]).to include("tags" => include("title" => "Song")).and(satisfy { (it.keys - StoredFilesMediaProbe::FORMAT_FIELDS).empty? })
  end

  it "takes no options" do
    expect { probed({ format: {}, streams: [] }.to_json, show_entries: "format") }.to raise_error(HotCell::UnreadableInput)
  end
end
