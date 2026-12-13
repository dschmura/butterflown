# frozen_string_literal: true

# Both operations open only the release's container formats and the decoders its kinds need, so a playlist, a concat
# list, an SVG or an FFV1 stream never opens; ffprobe refuses a whole file whose cover art it cannot decode, so mjpeg and png stay.
module StoredFilesMediaInput
  DEMUXERS = %w[mp3 mov mp4 m4a 3gp 3g2 mj2 wav aiff flac ogg matroska webm amr aac].freeze
  DECODERS = %w[
    mp3float mp3 aac aac_fixed alac flac vorbis opus amrnb amrwb pcm_u8 pcm_s8 pcm_s16le pcm_s16be pcm_s24le pcm_s24be pcm_s32le pcm_s32be
    pcm_f32le pcm_f32be pcm_f64le pcm_f64be pcm_alaw pcm_mulaw h264 hevc vp8 vp9 av1 libdav1d mpeg4 mov_text subrip srt webvtt mjpeg png
  ].freeze
  OPENS = [ "-protocol_whitelist", "file,pipe", "-format_whitelist", DEMUXERS.join(","), "-codec_whitelist", DECODERS.join(",") ].freeze
end

# Reads a recording's format and streams; the cell answers only the fields cleaning reads, never ffprobe's whole report.
class StoredFilesMediaProbe < ::HotCell::Operation
  operation "stored_files.media.probe"

  limits deadline: 60, memory: 1024 * 1024**2, file_size: 1024**2, open_files: 64

  # tags and side_data_list are strings the uploader wrote; the app must treat every one as untrusted.
  FORMAT_FIELDS = %w[format_name duration bit_rate tags].freeze
  STREAM_FIELDS = %w[
    index codec_type codec_name channels channel_layout width height duration r_frame_rate disposition tags side_data_list
    color_transfer color_primaries
  ].freeze

  def perform(inputs, _outputs, **options)
    source, = inputs
    raise ::HotCell::UnreadableInput, "this operation takes no options" unless options.empty?

    result = run_tool("ffprobe", "-v", "error", *StoredFilesMediaInput::OPENS, "-print_format", "json", "-show_format", "-show_streams", source.fd_path,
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

# Cleans a recording with the flags the app passes, checked here against the flags cleaning uses; the cell supplies the
# one input and the one output, so no argument may name a file, a protocol or a filter that opens one.
class StoredFilesMediaFfmpeg < ::HotCell::Operation
  operation "stored_files.media.ffmpeg"

  limits deadline: 880, memory: 2048 * 1024**2, file_size: 600 * 1024**2, open_files: 64

  FLAGS = %w[
    -map -map_metadata -map_chapters -fflags -c:a -c:v -b:a -ac -ar -t -vf -r -pix_fmt -profile:v -crf -preset -movflags -frames:v
    -ss -metadata -f
  ].freeze
  SWITCHES = %w[-dn -sn -an -vn].freeze
  FILTERS = %w[scale zscale tonemap format fps transpose setsar].freeze
  FORMATS = %w[mp4 ipod mp3 webvtt image2].freeze
  PROTOCOL = /(?:\A|[=,])(?:concat|file|pipe|subfile|data):/i
  # Fixes ffmpeg's decoding and encoding thread count whatever the host's cores; by default the count grows with them.
  THREADS = %w[-threads 2].freeze

  def perform(inputs, outputs, **options)
    source, = inputs
    output, = outputs
    raise ::HotCell::UnreadableInput, "the only option is args, an Array of Strings" unless options.keys == [ :args ]

    format, flags = checked(options[:args])
    result = run_tool("ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", *StoredFilesMediaInput::OPENS, *THREADS,
                      "-i", source.fd_path, *flags, *THREADS, "-f", format, "-y", output.fd_path, pass: [ source.to_io, output.to_io ])
    raise ::HotCell::UnreadableInput, "ffmpeg exited #{result.status.exitstatus}" unless result.ok?

    {}
  end

  private
    def checked(args)
      refuse "args must be an Array of Strings" unless args.is_a?(Array) && args.all?(String)

      pairs = paired(args.dup)
      formats = pairs.select { |flag, _| flag == "-f" }
      refuse "args must name exactly one output format" unless formats.one?

      [ formats.first.last, (pairs - formats).flatten ]
    end

    def paired(tokens)
      pairs = []
      until tokens.empty?
        flag = tokens.shift
        next pairs << [ flag ] if SWITCHES.include?(flag)
        refuse "#{flag} is not a flag cleaning uses" unless FLAGS.include?(flag)

        value = tokens.shift
        refuse "#{flag} needs an allowed value" unless value && allowed?(flag, value)
        pairs << [ flag, value ]
      end
      pairs
    end

    # A slash refuses a path and a URL alike; a protocol counts at a value's start or after = or a comma.
    # A value starts with "-" only as a negative number, like -map_metadata -1.
    def allowed?(flag, value)
      return false if value.include?("\0") || value.match?(%r{[/\\]}) || value.match?(PROTOCOL) || value.match?(/\A-(?!\d+\z)/)

      case flag
      when "-f" then FORMATS.include?(value)
      when "-vf" then filters?(value)
      else true
      end
    end

    # Unquoted, unlabelled and one chain, so the comma split below sees every filter ffmpeg will.
    def filters?(graph)
      !graph.match?(/['"\[\];]/) && graph.split(",", -1).all? { FILTERS.include?(it[/\A[^=]*/]) }
    end

    def refuse(reason) = raise(::HotCell::UnreadableInput, reason)
end
