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

  it "puts a seek before the input, as its own number of seconds" do
    command = in_bare_ruby(%q(print StoredFilesMediaCommand.ffmpeg("/in", "/out", %w[-frames:v 1 -f image2], seek: 12).join(" ")))

    expect(command).to end_with("-threads 2 -ss 12.000 -i /in -frames:v 1 -threads 2 -f image2 -y /out")
  end

  it "refuses a seek that is not a finite number of seconds, zero or more" do
    seeks = [ %q("5"), "-1", "-0.5", "Float::NAN", "Float::INFINITY", "true", "[ 1 ]", "{}" ]

    results = seeks.map { |seek| in_bare_ruby("begin; StoredFilesMediaCommand.ffmpeg('/in', '/out', %w[-f mp4], seek: (#{seek})); print 'allowed'; rescue StoredFilesMediaCommand::Refusal; print 'refused'; end") }

    expect(results).to all(eq("refused"))
  end

  it "takes a seek of zero, an integer or a fraction, and no seek at all" do
    seeks = [ "0", "7", "0.5", "nil" ]

    results = seeks.map { |seek| in_bare_ruby("begin; StoredFilesMediaCommand.ffmpeg('/in', '/out', %w[-f mp4], seek: #{seek}); print 'allowed'; rescue StoredFilesMediaCommand::Refusal; print 'refused'; end") }

    expect(results).to all(eq("allowed"))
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

  it "keeps a stream's average frame rate and each chapter's times and tags, which name the uploader's own words" do
    printed = %q({"format":{},"streams":[{"avg_frame_rate":"30/1","r_frame_rate":"1000/1"}],"chapters":[{"id":1,"time_base":"1/1000","start_time":"0.000000","end_time":"1.000000","tags":{"title":"Opening"}}]})

    answer = in_bare_ruby("require 'json'; print JSON.generate(StoredFilesMediaCommand.answered(JSON.parse(%q(#{printed}))))")

    expect(JSON.parse(answer)).to eq("format" => {}, "streams" => [ { "avg_frame_rate" => "30/1", "r_frame_rate" => "1000/1" } ],
                                     "chapters" => [ { "start_time" => "0.000000", "end_time" => "1.000000", "tags" => { "title" => "Opening" } } ])
  end

  it "refuses chapters that are not a list of objects" do
    results = [ %q({"format":{},"streams":[],"chapters":{}}), %q({"format":{},"streams":[],"chapters":[1]}) ].map do |printed|
      in_bare_ruby("require 'json'; begin; StoredFilesMediaCommand.answered(JSON.parse(%q(#{printed}))); print 'allowed'; rescue StoredFilesMediaCommand::Refusal; print 'refused'; end")
    end

    expect(results).to all(eq("refused"))
  end

  it "seeks only to a plain number of seconds, and turns off only the encoder's closed captions" do
    allowed = [ %w[-ss 1], %w[-ss 0], %w[-ss 0.5], %w[-a53cc 0] ]
    refused = [ %w[-ss -1], %w[-ss 00:00:01], %w[-ss 1e3], %w[-ss .5], %w[-ss 1.], %w[-ss 1s], %w[-ss +1], %w[-a53cc 1], %w[-a53cc -1] ]

    results = (allowed + refused).map { |args| in_bare_ruby("begin; StoredFilesMediaCommand.ffmpeg('/in', '/out', #{(args + %w[-f mp4]).inspect}); print 'allowed'; rescue StoredFilesMediaCommand::Refusal; print 'refused'; end") }

    expect(results).to eq(([ "allowed" ] * allowed.size) + ([ "refused" ] * refused.size))
  end
end
