# frozen_string_literal: true

# Reads a recording's format and streams; the cell answers only the fields cleaning reads, never ffprobe's whole report.
class StoredFilesMediaProbe < ::HotCell::Operation
  operation "stored_files.media.probe"

  limits deadline: 60, memory: 1024 * 1024**2, file_size: 1024**2, open_files: 64

  FORMAT_FIELDS = %w[format_name duration bit_rate tags].freeze
  STREAM_FIELDS = %w[
    index codec_type codec_name channels channel_layout width height duration r_frame_rate disposition tags side_data_list
    color_transfer color_primaries
  ].freeze

  def perform(inputs, _outputs, **options)
    source, = inputs
    raise ::HotCell::UnreadableInput, "this operation takes no options" unless options.empty?

    result = run_tool("ffprobe", "-v", "error", "-print_format", "json", "-show_format", "-show_streams", source.fd_path,
                      pass: [ source.to_io ], capture: 1024**2)
    raise ::HotCell::UnreadableInput, "ffprobe exited #{result.status.exitstatus}" unless result.ok?

    answered(JSON.parse(result.out))
  rescue JSON::ParserError
    raise ::HotCell::UnreadableInput, "ffprobe said something that is not JSON"
  end

  private
    def answered(probe)
      format, streams = probe.values_at("format", "streams") if probe.is_a?(Hash)
      unless format.is_a?(Hash) && streams.is_a?(Array) && streams.all?(Hash)
        raise ::HotCell::UnreadableInput, "ffprobe answered no format and streams"
      end

      { "format" => format.slice(*FORMAT_FIELDS), "streams" => streams.map { it.slice(*STREAM_FIELDS) } }
    end
end
