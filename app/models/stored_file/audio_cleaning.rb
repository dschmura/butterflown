class StoredFile < ApplicationRecord
  # Makes an uploaded recording a fresh M4A of its sound alone, within its length. See /docs/developer/stored-files.
  module AudioCleaning
    Refused = StoredFile::Cleaning::Refused
    Cleaned = StoredFile::Cleaning::Cleaned
    # The tags a container writes itself; any other tag in the output is something the uploader put there.
    KEPT_TAGS = %w[encoder major_brand minor_version compatible_brands handler_name vendor_id language].freeze
    # What exiftool must not find in the output: where it was made, who made it and what they wrote about it.
    LEFTOVER_DETAILS = %w[gps_latitude gps_longitude author title description location keywords copyright event].freeze
    # What ffmpeg itself writes: its muxer, Lavf, or its codec library and encoder, Lavc libx264, each with a version or not.
    FFMPEG_ENCODER = /\A(?:Lavf(?:\d+\.\d+\.\d+)?|Lavc(?:\d+\.\d+\.\d+)? \w+)\z/
    STRIPPING = %w[-map_metadata -1 -map_chapters -1 -fflags +bitexact].freeze
    DECODE = %w[-ac 2 -ar 48000 -c:a pcm_s16le -f wav].freeze
    ENCODE = %w[-c:a aac -b:a 160k -ac 2 -movflags +faststart -f ipod].freeze
    # Cuts the decoded copy a second past the limit; a recording faking its timestamps ignores it. See /docs/developer/stored-files.
    MEASURE_SLACK = 1
    LENGTH_SLACK = 1

    module_function

    # track is the ordinal among the file's audio streams; without it the default stream, else the first.
    def clean(io, seconds:, track: nil)
      raise Refused.new(:not_allowed) unless track.nil? || (track.is_a?(Integer) && track >= 0)

      Tempfile.create("recording", binmode: true) do |source|
        IO.copy_stream(io, source)
        source.flush
        raise Refused.new(:not_allowed) unless StoredFile::CONTENT_TYPES_BY_KIND.fetch("audio").include?(sniffed_type(source))

        report = StoredFile::MediaTools.probe(source.path)
        audio = audio_streams(report)
        raise Refused.new(:no_audio) if audio.empty?
        raise Refused.new(:too_long) if length_of(report, audio) > seconds

        index = track || audio.index { it.dig("disposition", "default") == 1 } || 0
        raise Refused.new(:not_allowed) unless audio[index]

        encoded(source.path, index, seconds)
      end
    rescue Refused, ::HotCell::TransientFailure
      raise
    # A hostile file breaks a probe's shape in ways no list names, so any error refuses it now, never leaving it stuck.
    rescue StandardError => error
      Rails.logger.warn("StoredFile audio was not cleaned: #{error.class}")
      Rails.error.report(error, handled: true)
      raise Refused.new(:not_cleaned)
    end

    # The length the container claims, in seconds: the longer of its own and its longest audio stream's. Claimed, never measured.
    def duration(path)
      report = StoredFile::MediaTools.probe(path)
      length_of(report, audio_streams(report))
    end

    # No container is trusted: the sound is decoded to a WAV, whose length is its sample count, and encoded afresh from that.
    def encoded(path, index, seconds)
      output = Tempfile.create([ "cleaned", ".m4a" ]).tap(&:close).path
      cleaned = nil
      Dir.mktmpdir("recording") do |directory|
        decoded = File.join(directory, "decoded.wav")
        StoredFile::MediaTools.ffmpeg(path, decoded, [ "-map", "0:a:#{index}", *STRIPPING, "-t", (seconds + MEASURE_SLACK).to_s, *DECODE ])
        raise Refused.new(:too_long) if duration(decoded) > seconds

        StoredFile::MediaTools.ffmpeg(decoded, output, [ "-map", "0:a:0", *STRIPPING, "-t", seconds.to_s, *ENCODE ])
        verify!(output, seconds)
        cleaned = Cleaned.new(path: output, content_type: "audio/mp4", extension: "m4a", width: nil, height: nil)
      end
    ensure
      FileUtils.rm_f(output) unless cleaned
    end

    # The output is one audio stream within its length, with no tag the container did not write itself and none exiftool reads.
    def verify!(output, seconds)
      report = StoredFile::MediaTools.probe(output)
      streams = report["streams"]
      one_audio = streams.is_a?(Array) && streams.one? && streams.first["codec_type"] == "audio"
      length = Float(report.dig("format", "duration"), exception: false)
      raise Refused.new(:not_cleaned) unless one_audio && length && length <= seconds + LENGTH_SLACK
      raise Refused.new(:not_cleaned) if metadata_left?(output, report)
    end

    # Shared with video: a tag the container did not write itself, or anything exiftool reads, left in a cleaned output.
    def metadata_left?(output, report)
      ![ report["format"], *report["streams"] ].all? { only_kept_tags?(it["tags"]) } || (StoredFile::Details.read(output).keys & LEFTOVER_DETAILS).any?
    end

    # ffmpeg names itself Lavf or Lavc; a phone or an editing app that names itself in the encoder tag is the uploader's.
    def only_kept_tags?(tags)
      tags.nil? || (tags.is_a?(Hash) && tags.all? { |key, value| kept_tag?(key.to_s.downcase, value) })
    end

    def kept_tag?(key, value) = KEPT_TAGS.include?(key) && (key != "encoder" || FFMPEG_ENCODER.match?(value.to_s))

    def audio_streams(report)
      Array(report["streams"]).select { it["codec_type"] == "audio" }
    end

    def length_of(report, audio)
      [ report.dig("format", "duration"), *audio.map { it["duration"] } ].filter_map { Float(it, exception: false) }.max || 0.0
    end

    # What the bytes are, whatever they were named: the name is never given to Marcel, which would fall back to it.
    def sniffed_type(source)
      source.rewind
      Marcel::MimeType.for(source)
    end

    private_class_method :encoded, :verify!, :only_kept_tags?, :kept_tag?, :audio_streams, :length_of, :sniffed_type
  end
end
