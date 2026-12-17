class StoredFile < ApplicationRecord
  # What an uploaded file says about itself, read once by exiftool and kept only for the fields below. See /docs/developer/stored-files.
  module Details
    # Tags are tried in order, the first present one wins. Camera make, model, serials and owner names are never listed.
    SOURCES = {
      "taken_at" => %w[DateTimeOriginal CreateDate],
      "gps_latitude" => %w[GPSLatitude],
      "gps_longitude" => %w[GPSLongitude],
      "orientation" => %w[Orientation],
      "title" => %w[Headline ObjectName Title],
      "description" => %w[Caption-Abstract ImageDescription Description],
      "keywords" => %w[Keywords Subject],
      "alt" => %w[AltTextAccessibility],
      "author" => %w[Artist Creator By-line],
      "copyright" => %w[Copyright CopyrightNotice Rights],
      "location" => %w[Location Sub-location],
      "event" => %w[Event],
      "width" => %w[ImageWidth],
      "height" => %w[ImageHeight]
    }.freeze
    # A recording's own tags, from its probe, by lowercased key. Untrusted strings: each goes through text.
    RECORDING_SOURCES = { "title" => "title", "author" => "artist", "description" => "comment", "album" => "album" }.freeze
    # A phone's own creation date keeps the day where it was recorded; creation_time is in UTC.
    RECORDED_ON = %w[date com.apple.quicktime.creationdate creation_time].freeze
    # A phone writes its position in ISO 6709 decimal degrees; any other form is not read.
    PLACES = %w[location com.apple.quicktime.location.iso6709].freeze
    ISO6709 = %r{\A([+-]\d{1,2}(?:\.\d+)?)([+-]\d{1,3}(?:\.\d+)?)(?:[+-]\d+(?:\.\d+)?)?/?\z}
    CHAPTER_LIMIT = 100
    # A stream's language as an ISO 639 code; "und" is the code for none.
    LANGUAGE = /\A[a-z]{2,3}\z/
    UNDETERMINED = "und"
    FIELDS = (SOURCES.keys + %w[album filename chapters]).freeze
    OFFSETS = { "DateTimeOriginal" => "OffsetTimeOriginal", "CreateDate" => "OffsetTimeDigitized" }.freeze
    TAGS = (SOURCES.values.flatten + OFFSETS.values + %w[OffsetTime MIMEType]).uniq.freeze
    # What a cleaned recording must not hold, for leftovers: the media cell's own list, which a spec keeps equal.
    LEFTOVER_TAGS = %w[
      GPS* Location* *Make *Model Software Encoder Author Artist Creator Title Comment SoftwareVersion CreatorTool *Serial* ContentIdentifier
      DisplayName Description Copyright MIMEType Error Warning
    ].freeze
    # exiftool warns, never errs, when it stops reading early; only a warning it marks minor leaves the read whole.
    MINOR_WARNING = /\A\[minor\]/
    READERS = {
      "taken_at" => :taken_at_from, "gps_latitude" => :gps_latitude_from, "gps_longitude" => :gps_longitude_from,
      "orientation" => :orientation_from, "description" => :description_from, "keywords" => :keywords_from, "width" => :width_from, "height" => :height_from
    }.freeze
    EXIFTOOL = "exiftool"
    DEADLINE = 10
    CAMERA_PLACEHOLDERS = [ "olympus digital camera", "sony dsc", "digital camera", "dcim" ].freeze
    TEXT_LIMIT = 2_000
    INVISIBLE = /(?![\u061C\u200C-\u200F])\p{Cf}/
    KEYWORD_LIMIT = 50
    TAKEN_AT = /\A(\d{4}):(\d\d):(\d\d)[ T](\d\d:\d\d:\d\d)(?:\.\d+)?(Z|[+-]\d\d:\d\d)?\z/

    module_function

    # The same read for a file the caller has already typed: no filename, no gate on the upload types. A restarting cell is raised.
    def read(path)
      tags = raw_tags(path)
      tags ? normalized(tags) : {}
    rescue ::HotCell::TransientFailure
      raise
    rescue StandardError => error
      Rails.logger.warn("StoredFile details were not read: #{error.class}")
      {}
    end

    # Every LEFTOVER_TAGS tag a cleaned file holds, keyed group:name, never passed unread. No exiftool refuses as media_tool_missing;
    # a read that failed, erred, warned of more than a minor flaw, named a tag twice or never named the type, as not_cleaned.
    def leftovers(path)
      tags = StoredFiles::HotCell::Media::Leftovers.enabled? ? leftovers_from_cell(path) : leftovers_here(path)
      raise StoredFile::Cleaning::Refused.new(:not_cleaned) unless read_whole?(tags)

      tags.except("SourceFile")
    rescue StoredFile::Cleaning::Refused, ::HotCell::TransientFailure
      raise
    rescue Errno::ENOENT
      raise StoredFile::Cleaning::Refused.new(:media_tool_missing)
    rescue StandardError
      raise StoredFile::Cleaning::Refused.new(:not_cleaned)
    end

    # In the Hot Cell when it is on, here otherwise. Empty, never an error, when exiftool is missing, fails or finds a type not allowed.
    def extract(io, filename:)
      Tempfile.create("details", binmode: true) do |source|
        IO.copy_stream(io, source)
        source.flush
        tags = tags_of(source.path)
        tags ? normalized(tags).merge("filename" => File.basename(filename.to_s).presence).compact : {}
      end
    rescue StandardError => error
      Rails.logger.warn("StoredFile details were not read: #{error.class}")
      {}
    end

    def raw_tags(path) = StoredFiles::HotCell::Details::Exiftool.enabled? ? tags_from_cell(path) : tags_here(path)

    def tags_of(path)
      tags = raw_tags(path)
      tags if StoredFile::UPLOAD_CONTENT_TYPES.include?(tags&.fetch("File:MIMEType", nil))
    end

    def tags_from_cell(path)
      File.open(path, "rb") do |source|
        StoredFiles::HotCell::Details::Exiftool.perform_in_hotcell([ source ], []).to_h.transform_keys(&:to_s)
      end
    end

    def read_whole?(tags)
      tags.is_a?(Hash) && tags["File:MIMEType"].present? && !tags.key?("ExifTool:Error") && (!tags.key?("ExifTool:Warning") || MINOR_WARNING.match?(tags["ExifTool:Warning"].to_s))
    end

    def leftovers_from_cell(path)
      File.open(path, "rb") { |source| StoredFiles::HotCell::Media::Leftovers.perform_in_hotcell([ source ], []).to_h.transform_keys(&:to_s) }
    end

    def leftovers_here(path) = JSON.parse(run_exiftool(path, "-a", "-u", tags: LEFTOVER_TAGS).to_s, allow_duplicate_key: false).first

    def tags_here(path)
      output = run_exiftool(path)
      JSON.parse(output).first if output
    rescue Errno::ENOENT
      nil
    end

    # Killed at the deadline and its output discarded, so a hostile file cannot hold the process; stderr is read and dropped.
    def run_exiftool(path, *flags, tags: TAGS)
      Open3.popen3(ENV.slice("PATH"), EXIFTOOL, "-j", "-n", *flags, "-G1", *tags.map { |tag| "-#{tag}" }, path, unsetenv_others: true) do |stdin, stdout, stderr, waiter|
        stdin.close
        readers = [ stdout, stderr ].map { |stream| Thread.new { stream.read } }
        finished = waiter.join(DEADLINE)
        Process.kill("KILL", waiter.pid) unless finished
        waiter.join
        output, = readers.map(&:value)
        output if finished && waiter.value.success?
      end
    end

    # The format's tags, then the chosen stream's (the default, else the first audio stream) for any the format lacks; a
    # video's position and chapters too.
    def from_probe(report)
      tags = recording_tags(report)
      latitude, longitude = place(tags)
      RECORDING_SOURCES.transform_values { text(tags[it]) }
                       .merge("taken_at" => RECORDED_ON.lazy.filter_map { recorded_on(tags[it]) }.first, "gps_latitude" => latitude,
                              "gps_longitude" => longitude, "chapters" => chapters(report["chapters"]).presence).compact
    rescue StandardError => error
      Rails.logger.warn("StoredFile recording details were not read: #{error.class}")
      {}
    end

    # Each audio and video stream, cover pictures aside, numbered within its kind as the cleaners count tracks. Never a title or other tag.
    def streams(report)
      counted = Hash.new(-1)
      Array(report["streams"]).filter_map do |stream|
        next unless stream.is_a?(Hash) && stream["codec_type"].in?(%w[audio video])
        next if stream["disposition"].is_a?(Hash) && stream["disposition"]["attached_pic"] == 1

        kind = stream["codec_type"]
        { "kind" => kind, "track" => counted[kind] += 1, "language" => language(stream["tags"]), "channels" => (channels(stream["channels"]) if kind == "audio") }.compact
      end
    end

    def language(tags)
      code = tags.to_h { |key, value| [ key.to_s.downcase, value ] }["language"] if tags.is_a?(Hash)
      code if code.is_a?(String) && LANGUAGE.match?(code) && code != UNDETERMINED
    end

    def channels(count) = (count if count.is_a?(Integer) && count.positive?)

    def recording_tags(report)
      audio = Array(report["streams"]).select { it.is_a?(Hash) && it["codec_type"] == "audio" }
      chosen = audio.find { it["disposition"].is_a?(Hash) && it["disposition"]["default"] == 1 } || audio.first
      [ report["format"], chosen ].each_with_object({}) do |part, tags|
        next unless part.is_a?(Hash) && part["tags"].is_a?(Hash)

        part["tags"].each { |key, value| tags[key.to_s.downcase] ||= value }
      end
    end

    # A day the calendar holds, kept as the date alone; a year, or any other shape, is no date.
    def recorded_on(value) = date(value)&.iso8601

    def place(tags)
      match = PLACES.lazy.filter_map { ISO6709.match(tags[it].to_s) }.first or return
      latitude, longitude = coordinate(Float(match[1]), 90), coordinate(Float(match[2]), 180)
      [ latitude, longitude ] if latitude && longitude
    end

    # Each chapter with a start, as its start in seconds and its title through the text rules.
    def chapters(list)
      Array(list).filter_map do |chapter|
        start = Float(chapter["start_time"], exception: false) if chapter.is_a?(Hash)
        next unless start&.finite? && start >= 0

        title = text(chapter["tags"].to_h.transform_keys { it.to_s.downcase }["title"]) if chapter["tags"].is_a?(Hash)
        { "start" => start, "title" => title }.compact
      end.first(CHAPTER_LIMIT)
    end

    # "1:15 Title", how a kept chapter is shown; nil for anything that is not one.
    def chapter_label(chapter)
      start = chapter["start"] if chapter.is_a?(Hash)
      return unless start.is_a?(Numeric) && start.finite? && start >= 0

      [ clock(start.floor), chapter["title"].presence ].compact.join(" ")
    end

    def clock(total)
      hours, rest = total.divmod(3600)
      minutes, seconds = rest.divmod(60)
      hours.positive? ? format("%d:%02d:%02d", hours, minutes, seconds) : format("%d:%02d", minutes, seconds)
    end

    def normalized(tags)
      composite, plain = tags.partition { |key, _| key.to_s.start_with?("Composite:") }
      values = (plain + composite).to_h { |key, value| [ key.to_s.split(":", 2).last, value ] }
      SOURCES.to_h { |field, names| [ field, value_for(field, names, values) ] }.compact
    end

    def value_for(field, names, values)
      reader = READERS.fetch(field, :text_from)
      names.each do |name|
        value = send(reader, values, name)
        return value if value
      end
      nil
    end

    # A camera whose clock was never set writes 0000:00:00; that, or any day no calendar holds, is no date.
    def taken_at_from(values, name)
      match = TAKEN_AT.match(values[name].to_s) or return
      return unless Date.valid_date?(match[1].to_i, match[2].to_i, match[3].to_i)

      offset = match[5] || values[OFFSETS[name]].presence || values["OffsetTime"].presence
      "#{match[1]}-#{match[2]}-#{match[3]}T#{match[4]}#{offset if offset.to_s.match?(/\A(Z|[+-]\d\d:\d\d)\z/)}"
    end

    def gps_latitude_from(values, name) = coordinate(values[name], 90)

    def gps_longitude_from(values, name) = coordinate(values[name], 180)

    def orientation_from(values, name) = values[name].then { |value| value if value.is_a?(Integer) && value.between?(1, 8) }

    def width_from(values, name) = positive(values[name])

    def height_from(values, name) = positive(values[name])

    def keywords_from(values, name)
      words = Array(values[name]).filter_map { |word| text(word) }.first(KEYWORD_LIMIT)
      words.presence
    end

    def coordinate(value, limit) = (value.to_f if value.is_a?(Numeric) && value.abs <= limit)

    def description_from(values, name)
      text = text_from(values, name)
      text unless CAMERA_PLACEHOLDERS.include?(text&.downcase)
    end

    def positive(value) = (value if value.is_a?(Integer) && value.positive?)

    def text_from(values, name) = text(values[name])

    # A kept date taken as its day, or nil for anything else, so a value stored before dates were checked never raises.
    def date(value)
      match = /\A(\d{4})-(\d\d)-(\d\d)/.match(value.to_s) or return
      year, month, day = match.captures.map(&:to_i)
      Date.new(year, month, day) if Date.valid_date?(year, month, day)
    end

    # ALM, LRM and RLM stay for right-to-left titles, ZWNJ and ZWJ for word shapes and emoji; every other format character goes.
    def text(value)
      return unless value.is_a?(String) || value.is_a?(Numeric)

      value.to_s.scrub("").gsub(/[[:cntrl:]\u202A-\u202E\u2066-\u2069\u2028\u2029]/, " ").gsub(INVISIBLE, "").strip.first(TEXT_LIMIT).presence
    end

    private_class_method :raw_tags, :tags_of, :tags_from_cell, :tags_here, :read_whole?, :leftovers_from_cell, :leftovers_here, :normalized, :value_for, :taken_at_from, :gps_latitude_from, :gps_longitude_from,
                         :orientation_from, :description_from, :language, :channels, :recording_tags, :recorded_on, :place, :chapters, :clock, :run_exiftool, :width_from, :height_from, :keywords_from, :coordinate, :positive, :text_from
  end
end
