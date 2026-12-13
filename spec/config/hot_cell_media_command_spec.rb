require "rails_helper"

# The one list of what the media cell lets ffmpeg open and be told; the app reads it too, so dev and test refuse what production refuses.
RSpec.describe "The media command" do
  def command_file = Rails.root.join("hotcell/media/operations/stored_files_media_command.rb").to_s

  def in_bare_ruby(code)
    IO.popen([ RbConfig.ruby, "--disable-gems", "-e", "require ARGV.first; #{code}", command_file ], err: [ :child, :out ], &:read)
  end

  it "loads in a Ruby that has no Hot Cell server, which is how the app loads it" do
    expect(in_bare_ruby("print defined?(::HotCell).inspect")).to eq("nil")
  end

  it "builds ffmpeg's whole command from the one source and output, whatever the app passes" do
    opens = in_bare_ruby("print StoredFilesMediaCommand::OPENS.join(' ')")

    command = in_bare_ruby(%q(print StoredFilesMediaCommand.ffmpeg("/in", "/out", %w[-map_metadata -1 -f ipod -ac 2]).join(" ")))

    expect(command).to eq("-nostdin -hide_banner -loglevel error #{opens} -threads 2 -i /in -map_metadata -1 -ac 2 -threads 2 -f ipod -y /out")
  end

  it "refuses an argument that names a file, a protocol, a second format or an unknown flag" do
    refusals = [ %w[-f mp4 -i /etc/passwd], %w[-f mp4 -metadata title=file:x], %w[-f mp4 -f ipod], %w[-ac 2], %w[-f mp4 -loglevel debug], %w[-f mp4 -vf movie=x] ]

    results = refusals.map { |args| in_bare_ruby("begin; StoredFilesMediaCommand.ffmpeg('/in', '/out', #{args.inspect}); print 'allowed'; rescue StoredFilesMediaCommand::Refusal; print 'refused'; end") }

    expect(results).to all(eq("refused"))
  end

  it "keeps only the fields cleaning reads from what ffprobe printed" do
    printed = %q({"format":{"format_name":"mp3","filename":"x"},"streams":[{"index":0,"codec_type":"audio","extra":1}]})

    answer = in_bare_ruby("require 'json'; print JSON.generate(StoredFilesMediaCommand.answered(JSON.parse(%q(#{printed}))))")

    expect(JSON.parse(answer)).to eq("format" => { "format_name" => "mp3" }, "streams" => [ { "index" => 0, "codec_type" => "audio" } ])
  end
end
