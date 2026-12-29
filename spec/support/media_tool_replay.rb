# frozen_string_literal: true

# Tag a group `:replay_media_tools` when it runs the media tools only to reach the state it tests.
# See /docs/developer/testing (Replaying the media tools).
class MediaToolReplay
  def self.for_this_process = @for_this_process ||= new

  def initialize
    @kept = {}
  end

  def fetch(command, output: nil)
    key = command.map { part_of_key(it, output) }
    answer, written = @kept[key]
    if answer
      File.binwrite(output, written) if output
      return answer.dup
    end

    yield.tap { |fresh| @kept[key] = [ fresh.dup, (File.binread(output) if output) ] if fresh }
  end

  private

  def part_of_key(part, output)
    return :output if output && part == output
    return part unless part.is_a?(String) && File.file?(part)

    [ File.extname(part), Digest::SHA256.file(part).hexdigest ]
  end
end

module ReplaysMediaTools
  def replay_media_tools
    replay = MediaToolReplay.for_this_process

    allow(StoredFile::MediaTools).to receive(:run).and_wrap_original do |original, binary, arguments, deadline|
      output = arguments.last if File.basename(binary) == "ffmpeg" && arguments[-2] == "-y"
      replay.fetch([ binary, deadline, *arguments ], output:) { original.call(binary, arguments, deadline) }
    end

    allow(StoredFile::Details).to receive(:run_exiftool).and_wrap_original do |original, path, *flags, **options|
      tool = [ StoredFile::Details::EXIFTOOL, ENV["PATH"], StoredFile::Details::DEADLINE ]
      replay.fetch([ *tool, path, *flags, options ]) { original.call(path, *flags, **options) }
    end
  end
end

RSpec.configure do |config|
  config.include ReplaysMediaTools, :replay_media_tools
  config.before(:each, :replay_media_tools) { replay_media_tools }
end
