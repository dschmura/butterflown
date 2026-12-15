class StoredFile < ApplicationRecord
  # Makes an uploaded recording a fresh M4A of its sound alone, within its length. See /docs/developer/stored-files.
  module AudioCleaning
    Refused = StoredFile::Cleaning::Refused
    Cleaned = StoredFile::Cleaning::Cleaned
    Media = StoredFile::MediaCleaning
    ENCODE = %w[-c:a aac -b:a 160k -ac 2 -movflags +faststart -f ipod].freeze
    # Cuts the decoded copy a second past the limit; a recording faking its timestamps ignores it. See /docs/developer/stored-files.
    MEASURE_SLACK = 1

    module_function

    # track is the ordinal among the file's audio streams; without it the default stream, else the first.
    def clean(io, seconds:, track: nil)
      Media.refusing_unnamed_errors("audio") do
        raise Refused.new(:not_allowed) unless track.nil? || (track.is_a?(Integer) && track >= 0)

        Tempfile.create("recording", binmode: true) do |source|
          IO.copy_stream(io, source)
          source.flush
          raise Refused.new(:not_allowed) unless StoredFile::CONTENT_TYPES_BY_KIND.fetch("audio").include?(StoredFile::Cleaning.sniffed_type(source))

          report = StoredFile::MediaTools.probe(source.path)
          audio = Media.streams_of(report, "audio")
          raise Refused.new(:no_audio) if audio.empty?
          raise Refused.new(:too_long) if Media.length_of(report, audio) > seconds

          index = track || audio.index { it.dig("disposition", "default") == 1 } || 0
          raise Refused.new(:not_allowed) unless audio[index]

          encoded(source.path, index, seconds)
        end
      end
    end

    def duration(path) = Media.duration(path)

    # No container is trusted: the sound is decoded to a WAV, whose length is its sample count, and encoded afresh from that.
    def encoded(path, index, seconds)
      output = Tempfile.create([ "cleaned", ".m4a" ]).tap(&:close).path
      cleaned = nil
      Dir.mktmpdir("recording") do |directory|
        decoded = File.join(directory, "decoded.wav")
        StoredFile::MediaTools.ffmpeg(path, decoded, [ "-map", "0:a:#{index}", *Media::STRIPPING, "-t", (seconds + MEASURE_SLACK).to_s, *Media::DECODE ])
        raise Refused.new(:too_long) if duration(decoded) > seconds

        StoredFile::MediaTools.ffmpeg(decoded, output, [ "-map", "0:a:0", *Media::STRIPPING, "-t", seconds.to_s, *ENCODE ])
        verify!(output, seconds)
        cleaned = Cleaned.new(path: output, content_type: "audio/mp4", extension: "m4a", width: nil, height: nil)
      end
    ensure
      FileUtils.rm_f(output) if output && !cleaned
    end

    # The output is one audio stream within its length, with no tag the container did not write itself and none exiftool reads.
    def verify!(output, seconds)
      report = StoredFile::MediaTools.probe(output)
      streams = report["streams"]
      one_audio = streams.is_a?(Array) && streams.one? && streams.first["codec_type"] == "audio"
      length = Float(report.dig("format", "duration"), exception: false)
      raise Refused.new(:not_cleaned) unless one_audio && length && length <= seconds + Media::LENGTH_SLACK
      raise Refused.new(:not_cleaned) if Media.metadata_left?(output, report)
    end

    private_class_method :encoded, :verify!
  end
end
