# frozen_string_literal: true

# What the media cell lets ffmpeg open and be told, with no Hot Cell in it so the app loads this same file to run ffmpeg
# itself where the cell is off; the two can never disagree. /docs/developer/stored-files
module StoredFilesMediaCommand
  Refusal = Class.new(StandardError)

  # Both operations open only the release's container formats and the decoders its kinds need, so a playlist, a concat
  # list, an SVG or an FFV1 stream never opens; ffprobe refuses a whole file whose cover art it cannot decode, so mjpeg and png stay.
  DEMUXERS = %w[mp3 mov mp4 m4a 3gp 3g2 mj2 wav aiff flac ogg matroska webm amr aac].freeze
  DECODERS = %w[
    mp3float mp3 aac aac_fixed alac flac vorbis opus amrnb amrwb pcm_u8 pcm_s8 pcm_s16le pcm_s16be pcm_s24le pcm_s24be pcm_s32le pcm_s32be
    pcm_f32le pcm_f32be pcm_f64le pcm_f64be pcm_alaw pcm_mulaw h264 hevc vp8 vp9 av1 libdav1d mpeg4 mov_text subrip srt webvtt mjpeg png
  ].freeze
  # ffprobe refuses a whole file for a subtitle it cannot open, too; cleaning drops these, so ffmpeg never gets to open one.
  PROBED_SUBTITLES = %w[ssa ass dvdsub pgssub dvbsub cc_dec].freeze
  READS = [ "-protocol_whitelist", "file,pipe", "-format_whitelist", DEMUXERS.join(",") ].freeze
  OPENS = [ *READS, "-codec_whitelist", DECODERS.join(",") ].freeze
  PROBES = [ *READS, "-codec_whitelist", [ *DECODERS, *PROBED_SUBTITLES ].join(",") ].freeze

  # tags and side_data_list are strings the uploader wrote; the app must treat every one as untrusted.
  FORMAT_FIELDS = %w[format_name duration bit_rate tags].freeze
  STREAM_FIELDS = %w[
    index codec_type codec_name channels channel_layout width height duration r_frame_rate avg_frame_rate disposition tags side_data_list
    color_transfer color_primaries
  ].freeze
  CHAPTER_FIELDS = %w[start_time end_time tags].freeze

  FLAGS = %w[
    -map -map_metadata -map_chapters -fflags -c:a -c:v -b:a -ac -ar -t -vf -r -pix_fmt -profile:v -crf -preset -movflags -frames:v
    -metadata -f -a53cc -maxrate -bufsize
  ].freeze
  SWITCHES = %w[-dn -sn -an -vn].freeze
  FILTERS = %w[scale zscale tonemap format fps transpose setsar sidedata].freeze
  FORMATS = %w[mp4 ipod mp3 webvtt image2 wav].freeze
  PROTOCOL = /(?:\A|[=,])(?:concat|file|pipe|subfile|data):/i
  # Fixes ffmpeg's decoding and encoding thread count whatever the host's cores; by default the count grows with them.
  THREADS = %w[-threads 2].freeze

  module_function

  def probe(source)
    [ "-v", "error", *PROBES, "-print_format", "json", "-show_format", "-show_streams", "-show_chapters", source ]
  end

  def ffmpeg(source, output, args, seek: nil)
    format, flags = checked(args)
    [ "-nostdin", "-hide_banner", "-loglevel", "error", *OPENS, *THREADS, *seeking(seek), "-i", source, *flags, *THREADS, "-f", format, "-y", output ]
  end

  def answered(probe)
    format, streams, chapters = probe.values_at("format", "streams", "chapters") if probe.is_a?(Hash)
    refuse "ffprobe answered no format and streams" unless format.is_a?(Hash) && [ streams, chapters || [] ].all? { it.is_a?(Array) && it.all?(Hash) }

    { "format" => format.slice(*FORMAT_FIELDS), "streams" => streams.map { it.slice(*STREAM_FIELDS) }, "chapters" => chapters&.map { it.slice(*CHAPTER_FIELDS) } }.compact
  end

  def checked(args)
    refuse "args must be an Array of Strings" unless args.is_a?(Array) && args.all?(String)

    pairs = paired(args.dup)
    formats = pairs.select { |flag, _| flag == "-f" }
    refuse "args must name exactly one output format" unless formats.one?

    [ formats.first.last, (pairs - formats).flatten ]
  end

  # An input seek, before the file opens, so ffmpeg reads to the second asked for rather than decoding up to it.
  def seeking(seek)
    return [] if seek.nil?

    refuse "seek must be a finite number of seconds, zero or more" unless seek.is_a?(Numeric) && seek.real? && seek.to_f.finite? && seek >= 0
    [ "-ss", format("%.3f", seek) ]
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
    when "-a53cc" then value == "0"
    when "-vf" then filters?(value)
    else true
    end
  end

  # Unquoted, unlabelled and one chain, so the comma split below sees every filter ffmpeg will.
  def filters?(graph)
    !graph.match?(/['"\[\];]/) && graph.split(",", -1).all? { FILTERS.include?(it[/\A[^=]*/]) }
  end

  def refuse(reason) = raise(Refusal, reason)

  private_class_method :checked, :seeking, :paired, :allowed?, :filters?, :refuse
end
