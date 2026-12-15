# frozen_string_literal: true

require_relative "stored_files_media_command"

# Reads a recording's format and streams; the cell answers only the fields cleaning reads, never ffprobe's whole report.
class StoredFilesMediaProbe < ::HotCell::Operation
  operation "stored_files.media.probe"

  limits deadline: 60, memory: 1024 * 1024**2, file_size: 1024**2, open_files: 64

  FORMAT_FIELDS = StoredFilesMediaCommand::FORMAT_FIELDS

  def perform(inputs, _outputs, **options)
    source, = inputs
    raise ::HotCell::UnreadableInput, "this operation takes no options" unless options.empty?

    result = run_tool("ffprobe", *StoredFilesMediaCommand.probe(source.fd_path), pass: [ source.to_io ], capture: 1024**2)
    raise ::HotCell::UnreadableInput, "ffprobe exited #{result.status.exitstatus}" unless result.ok?

    StoredFilesMediaCommand.answered(JSON.parse(result.out, allow_duplicate_key: true))
  rescue JSON::ParserError
    raise ::HotCell::UnreadableInput, "ffprobe said something that is not JSON"
  rescue StoredFilesMediaCommand::Refusal => error
    raise ::HotCell::UnreadableInput, error.message
  end
end

# Cleans a recording with the flags the app passes, checked against the flags cleaning uses; the cell supplies the
# one input and the one output, so no argument may name a file, a protocol or a filter that opens one.
class StoredFilesMediaFfmpeg < ::HotCell::Operation
  operation "stored_files.media.ffmpeg"

  limits deadline: 880, memory: 2048 * 1024**2, file_size: 600 * 1024**2, open_files: 64

  def perform(inputs, outputs, **options)
    source, = inputs
    output, = outputs
    raise ::HotCell::UnreadableInput, "the only options are args, an Array of Strings, and an optional seek in seconds" unless options.keys.sort == [ :args ] || options.keys.sort == %i[args seek]

    result = run_tool("ffmpeg", *StoredFilesMediaCommand.ffmpeg(source.fd_path, output.fd_path, options[:args], seek: options[:seek]), pass: [ source.to_io, output.to_io ])
    raise ::HotCell::UnreadableInput, "ffmpeg exited #{result.status.exitstatus}" unless result.ok?

    {}
  rescue StoredFilesMediaCommand::Refusal => error
    raise ::HotCell::UnreadableInput, error.message
  end
end

# Reads what cleaning must have taken out of a recording: where, by whom and with what it was made. The app refuses a
# cleaned file in which it finds any of them.
class StoredFilesMediaLeftovers < ::HotCell::Operation
  operation "stored_files.media.leftovers"

  limits deadline: 10, memory: 1024 * 1024**2, file_size: 1024**2, open_files: 64

  TAGS = %w[
    GPS* Location* *Make *Model Software Encoder Author Artist Creator Title Comment SoftwareVersion CreatorTool *Serial* ContentIdentifier
    DisplayName Description Copyright MIMEType Error Warning
  ].freeze

  def perform(inputs, _outputs, **options)
    source, = inputs
    raise ::HotCell::UnreadableInput, "this operation takes no options" unless options.empty?

    result = run_tool("exiftool", "-j", "-n", "-a", "-G1", "-u", *TAGS.map { "-#{it}" }, source.fd_path, pass: [ source.to_io ])
    raise ::HotCell::UnreadableInput, "exiftool exited #{result.status.exitstatus}" unless result.ok?

    tags = JSON.parse(result.out, allow_duplicate_key: false).first
    raise ::HotCell::UnreadableInput, "exiftool answered no object" unless tags.is_a?(Hash)

    tags.except("SourceFile")
  rescue JSON::ParserError
    raise ::HotCell::UnreadableInput, "exiftool said something that is not JSON, or named a tag twice"
  end
end
