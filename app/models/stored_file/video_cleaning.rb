class StoredFile < ApplicationRecord
  # Makes an uploaded video an upright H.264 and AAC MP4 within its limits, bounded by frames rather than its own
  # timestamps. Nothing calls it yet. See /docs/developer/stored-files.
  module VideoCleaning
    Refused = StoredFile::Cleaning::Refused
    Cleaned = StoredFile::Cleaning::Cleaned
    # Marcel names Matroska bytes application/x-matroska unless it is given a .mkv name, which it never is here.
    SNIFFED_TYPES = (StoredFile::VIDEO_CONTENT_TYPES + %w[application/x-matroska]).freeze
    STRIPPING = StoredFile::AudioCleaning::STRIPPING
    ENCODE = %w[
      -c:v libx264 -preset veryfast -crf 23 -profile:v high -pix_fmt yuv420p -c:a aac -b:a 160k -ac 2 -dn -sn -movflags +faststart -f mp4
    ].freeze
    LENGTH_SLACK = 1
    # "1080p" is a frame of 1920 by 1080 either way up: the long side is bound as well as the short one.
    WIDESCREEN = Rational(16, 9)
    # Debian's ffmpeg carries an HDR10 source's display description into the output; nothing else, a rotation above all, may stay.
    KEPT_SIDE_DATA = [ "Mastering display metadata", "Content light level metadata" ].freeze
    # PQ and HLG are HDR; zscale makes them linear light, tonemap brings them into SDR, and zscale writes bt709.
    HDR_TRANSFERS = %w[smpte2084 arib-std-b67].freeze
    TONEMAP = "zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv".freeze

    module_function

    # A track is the ordinal among the file's streams of its kind; without one, the first.
    def clean(io, seconds:, short_side:, fps:, audio_track: nil, video_track: nil)
      raise Refused.new(:not_allowed) unless [ audio_track, video_track ].all? { it.nil? || (it.is_a?(Integer) && it >= 0) }

      Tempfile.create("video", binmode: true) do |source|
        IO.copy_stream(io, source)
        source.flush
        raise Refused.new(:not_allowed) unless SNIFFED_TYPES.include?(StoredFile::Cleaning.sniffed_type(source))

        report = StoredFile::MediaTools.probe(source.path)
        video = streams_of(report, "video").reject { it.dig("disposition", "attached_pic") == 1 }
        audio = streams_of(report, "audio")
        raise Refused.new(:no_video) if video.empty?
        raise Refused.new(:too_long) if length_of(report, video + audio) > seconds

        picture = video[video_track || 0] or raise Refused.new(:not_allowed)
        sound = audio_track ? (audio[audio_track] or raise Refused.new(:not_allowed)) : audio.first
        raise Refused.new(:media_tool_missing) if hdr?(picture) && !StoredFile::MediaTools.tonemapping?

        encoded(source.path, picture, sound, seconds:, short_side:, fps:)
      end
    rescue Refused, ::HotCell::TransientFailure
      raise
    # A hostile file breaks a probe's shape in ways no list names, so any error refuses it now, never leaving it stuck.
    rescue StandardError => error
      Rails.logger.warn("StoredFile video was not cleaned: #{error.class}")
      Rails.error.report(error, handled: true)
      raise Refused.new(:not_cleaned)
    end

    # A constant rate, a frame count and a length bound the output, so timestamps that lie cannot lengthen it.
    def encoded(path, picture, sound, seconds:, short_side:, fps:)
      output = Tempfile.create([ "cleaned", ".mp4" ]).tap(&:close).path
      cleaned = nil
      rate = rate_for(picture, fps)
      width, height = upright_size(picture, short_side)
      maps = [ "-map", "0:#{Integer(picture["index"])}", *([ "-map", "0:#{Integer(sound["index"])}" ] if sound) ]
      filters = [ "fps=#{rate}", "scale=#{width}:#{height}", (TONEMAP if hdr?(picture)), "format=yuv420p" ].compact.join(",")
      bounds = [ "-r", rate, "-frames:v", (seconds * Rational(rate)).floor.to_s, "-t", seconds.to_s ]
      StoredFile::MediaTools.ffmpeg(path, output, [ *maps, *STRIPPING, "-vf", filters, *bounds, *ENCODE ])
      verify!(output, seconds:, short_side:, fps:)
      cleaned = Cleaned.new(path: output, content_type: "video/mp4", extension: "mp4", width:, height:)
    ensure
      FileUtils.rm_f(output) if output && !cleaned
    end

    # The rate the clip claims, at most the limit; the limit when it claims none or under a frame a second.
    def rate_for(stream, fps)
      numerator, denominator = stream["r_frame_rate"].to_s.split("/", 2).map { Integer(it, exception: false) }
      claimed = Rational(numerator, denominator) if numerator && denominator&.positive?
      rate = claimed && claimed >= 1 ? [ claimed, fps ].min : Rational(fps)
      rate.denominator == 1 ? rate.to_i.to_s : format("%.3f", rate)
    end

    # ffmpeg turns the picture upright before the filters run, so the scale is of the upright size, even on both sides.
    def upright_size(stream, short_side)
      sides = [ Integer(stream["width"]), Integer(stream["height"]) ]
      sides.reverse! if rotation_of(stream).abs % 180 == 90
      ratio = [ short_side.fdiv(sides.min), long_side(short_side).fdiv(sides.max), 1 ].min
      sides.map { [ (it * ratio / 2).floor * 2, 2 ].max }
    end

    def long_side(short_side) = (short_side * WIDESCREEN).floor

    def hdr?(stream) = HDR_TRANSFERS.include?(stream["color_transfer"])

    def rotation_of(stream)
      Array(stream["side_data_list"]).filter_map { Float(it["rotation"], exception: false) if it.is_a?(Hash) }.first.to_f.round
    end

    # One H.264 video within the size, rate and length, at most one AAC sound, no rotation, and nothing left in it.
    def verify!(output, seconds:, short_side:, fps:)
      report = StoredFile::MediaTools.probe(output)
      streams = report["streams"]
      video = streams_of(report, "video")
      audio = streams_of(report, "audio")
      raise Refused.new(:not_cleaned) unless streams.size == video.size + audio.size && video.one? && audio.size <= 1
      raise Refused.new(:not_cleaned) unless video.first["codec_name"] == "h264" && audio.all? { it["codec_name"] == "aac" }
      raise Refused.new(:not_cleaned) unless within?(report, video.first, seconds:, short_side:, fps:)
      raise Refused.new(:not_cleaned) if StoredFile::AudioCleaning.metadata_left?(output, report)

      measure_sound!(output, seconds) if audio.one?
    end

    # Sound whose timestamps lie runs past -t and its own header, so its length is measured as decoded samples.
    def measure_sound!(output, seconds)
      Dir.mktmpdir("video") do |directory|
        decoded = File.join(directory, "sound.wav")
        StoredFile::MediaTools.ffmpeg(output, decoded, [ "-map", "0:a:0", *STRIPPING, "-t", (seconds + LENGTH_SLACK).to_s, *StoredFile::AudioCleaning::DECODE ])
        raise Refused.new(:too_long) if StoredFile::AudioCleaning.duration(decoded) > seconds + LENGTH_SLACK
      end
    end

    def within?(report, video, seconds:, short_side:, fps:)
      lengths = [ report.dig("format", "duration"), *report["streams"].map { it["duration"] } ].compact.map { Float(it) }
      sides = [ Integer(video["width"]), Integer(video["height"]) ]
      sides.min <= short_side && sides.max <= long_side(short_side) && Rational(video["r_frame_rate"]) <= fps &&
        lengths.any? && lengths.all? { it <= seconds + LENGTH_SLACK } && Array(video["side_data_list"]).all? { it.is_a?(Hash) && KEPT_SIDE_DATA.include?(it["side_data_type"]) }
    end

    def streams_of(report, type)
      Array(report["streams"]).select { it["codec_type"] == type }
    end

    def length_of(report, streams)
      [ report.dig("format", "duration"), *streams.map { it["duration"] } ].filter_map { Float(it, exception: false) }.max || 0.0
    end

    private_class_method :encoded, :rate_for, :upright_size, :long_side, :hdr?, :rotation_of, :verify!, :measure_sound!, :within?, :streams_of, :length_of
  end
end
