class StoredFile < ApplicationRecord
  # What the audio and video cleaners share: the stripping flags, the measuring decode, the check for metadata left in an
  # output, and the refusal of an error nothing names. See /docs/developer/stored-files.
  module MediaCleaning
    Refused = StoredFile::Cleaning::Refused
    # The tags a container writes itself; any other tag in the output is something the uploader put there.
    KEPT_TAGS = %w[encoder major_brand minor_version compatible_brands handler_name vendor_id language].freeze
    # What exiftool must not find in the output: where it was made, who made it and what they wrote about it.
    LEFTOVER_DETAILS = %w[gps_latitude gps_longitude author title description location keywords copyright event].freeze
    # What ffmpeg itself writes: its muxer, Lavf, or its codec library and encoder, Lavc libx264, each with a version or not.
    FFMPEG_ENCODER = /\A(?:Lavf(?:\d+\.\d+\.\d+)?|Lavc(?:\d+\.\d+\.\d+)? \w+)\z/
    STRIPPING = %w[-map_metadata -1 -map_chapters -1 -fflags +bitexact].freeze
    DECODE = %w[-ac 2 -ar 48000 -c:a pcm_s16le -f wav].freeze
    LENGTH_SLACK = 1

    module_function

    # A hostile file breaks a probe's shape in ways no list names, so any error refuses it now, never leaving it stuck.
    def refusing_unnamed_errors(kind)
      yield
    rescue Refused, ::HotCell::TransientFailure
      raise
    rescue StandardError => error
      Rails.logger.warn("StoredFile #{kind} was not cleaned: #{error.class}")
      Rails.error.report(error, handled: true)
      raise Refused.new(:not_cleaned)
    end

    # The length the container claims, in seconds: the longer of its own and its longest audio stream's. Claimed, never measured.
    def duration(path)
      report = StoredFile::MediaTools.probe(path)
      length_of(report, streams_of(report, "audio"))
    end

    # A tag the container did not write itself, or anything exiftool reads, left in a cleaned output.
    def metadata_left?(output, report)
      ![ report["format"], *report["streams"] ].all? { only_kept_tags?(it["tags"]) } || (StoredFile::Details.read_checked(output).keys & LEFTOVER_DETAILS).any?
    end

    def streams_of(report, type)
      Array(report["streams"]).select { it["codec_type"] == type }
    end

    def length_of(report, streams)
      [ report.dig("format", "duration"), *streams.map { it["duration"] } ].filter_map { Float(it, exception: false) }.max || 0.0
    end

    # ffmpeg names itself Lavf or Lavc; a phone or an editing app that names itself in the encoder tag is the uploader's.
    def only_kept_tags?(tags)
      tags.nil? || (tags.is_a?(Hash) && tags.all? { |key, value| kept_tag?(key.to_s.downcase, value) })
    end

    def kept_tag?(key, value) = KEPT_TAGS.include?(key) && (key != "encoder" || FFMPEG_ENCODER.match?(value.to_s))

    private_class_method :only_kept_tags?, :kept_tag?
  end
end
