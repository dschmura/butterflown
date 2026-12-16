class StoredFile < ApplicationRecord
  # Writes an uploaded VTT or SRT again as WebVTT, from its cues alone. A sniffed type can't decide: Marcel doesn't know an
  # SRT with Windows line endings. See /docs/developer/stored-files.
  module CaptionCleaning
    CONTENT_TYPE = "text/vtt"
    Refused = StoredFile::Cleaning::Refused
    ARROW = "-->"
    TIME = /(?:(\d{1,3}):)?([0-5]\d):([0-5]\d)[.,](\d{3})/
    TIMING = /\A\s*#{TIME}\s+-->\s+#{TIME}(?:\s+(.*))?\z/
    SETTING = /\A(?:line|position|size|align|vertical):[\w.%,-]+\z/
    TOKEN = %r{<[/a-z\d][^<>]*>|[^<]+|<}i
    FORMATTING = /\A<(b|i|u)(?:[.\s][^>]*)?>\z/i
    VOICE = /\A<v(?:\.\S*)?\s+([^>]+)>\z/i
    CLOSING = %r{\A</(b|i|u|v)\s*>\z}i
    # SubRip's own placing and styling, such as {\an8}.
    DRAWING_CODE = /\{\\[^{}]*\}/
    # Seconds of silence that start a new paragraph in a transcript.
    PAUSE = 2
    LOOSE_AMPERSAND = /&(?!(?:amp|lt|gt|nbsp|lrm|rlm);)/

    module_function

    def clean(io)
      MediaCleaning.refusing_unnamed_errors("caption") do
        cues = cues_in(text_of(io))
        raise Refused.new(:not_allowed) if cues.empty?

        StoredFile::Cleaning::Cleaned.new(bytes: "WEBVTT\n\n#{cues.join("\n")}", content_type: CONTENT_TYPE, extension: "vtt", width: nil, height: nil)
      end
    end

    # What its owner sent, for the original's download.
    def type_of(io)
      io.rewind
      io.read(9).to_s.b.delete_prefix("\uFEFF".b).start_with?("WEBVTT") ? CONTENT_TYPE : "application/x-subrip"
    end

    # [speaker, words] for each paragraph of a caption this module wrote; the speaker is nil where a cue names none.
    def spoken_in(vtt)
      ended = nil
      vtt.dup.force_encoding(Encoding::UTF_8).split("\n\n").drop(1).each_with_object([]) do |cue, paragraphs|
        timing, words = cue.split("\n", 2)
        starts, ends = timing.scan(/(\d+):(\d+):(\d+\.\d+)/).map { |hours, minutes, seconds| hours.to_i * 3600 + minutes.to_i * 60 + seconds.to_f }
        paused = ended && starts - ended >= PAUSE
        words.to_s.split(/(?=<v )/).each do |part|
          speaker = plain(part[/\A<v ([^>]+)>/, 1]).presence
          said = plain(part)
          next if said.blank?

          last = paragraphs.last
          last && !paused && last.first == speaker ? last.last << " " << said : paragraphs << [ speaker, +said ]
          paused = false
        end
        ended = ends
      end
    end

    def plain(markup) = Nokogiri::HTML5.fragment(markup.to_s).text.squish

    def text_of(io)
      io.rewind
      text = io.read.to_s.dup.force_encoding(Encoding::UTF_8)
      raise Refused.new(:not_allowed) unless text.valid_encoding?

      text.delete_prefix("﻿").gsub(/\r\n?/, "\n").gsub(/[[:cntrl:]&&[^\n\t]]/, "")
    end

    # A cue runs from its timing line to a blank line or the next arrow; whatever lies outside one is dropped.
    def cues_in(text)
      timing = nil
      lines = []
      cues = []
      text.each_line(chomp: true) do |line|
        next lines << line unless line.blank? || line.include?(ARROW)

        cues << cue(timing, lines) if timing
        timing = timing_of(line)
        lines = []
      end
      cues << cue(timing, lines) if timing
      cues.compact
    end

    def cue(timing, lines)
      words = marked(lines.join("\n").gsub(DRAWING_CODE, ""))
      "#{timing}\n#{words}\n" if words.gsub(/<[^>]*>/, "").present?
    end

    def timing_of(line)
      match = TIMING.match(line) or return
      starts, ends = match.captures.first(8).each_slice(4).map { it.map(&:to_i) }
      return unless (ends <=> starts).positive?

      [ clock(starts), ARROW, clock(ends), *match[9].to_s.split.grep(SETTING) ].join(" ")
    end

    def clock(parts) = format("%02d:%02d:%02d.%03d", *parts)

    # Only these tags are written, each closed, and never one inside itself, so no more than four are ever open.
    def marked(text)
      open = []
      written = text.scan(TOKEN).map do |token|
        case token
        when FORMATTING then opened(open, $1.downcase)
        when VOICE then closed(open, "v") + opened(open, "v", escaped($1.squish))
        when CLOSING then closed(open, $1.downcase)
        when /\A<.+>\z/m then ""
        else escaped(token)
        end
      end
      written.join + open.reverse.map { "</#{it}>" }.join
    end

    def opened(open, name, voice = nil)
      return "" if open.include?(name)

      open << name
      "<#{[ name, voice ].compact.join(" ")}>"
    end

    def closed(open, name)
      return "" unless open.include?(name)

      open.slice!(open.index(name)..).reverse.map { "</#{it}>" }.join
    end

    def escaped(text) = text.gsub(LOOSE_AMPERSAND, "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")

    private_class_method :plain, :text_of, :cues_in, :cue, :timing_of, :clock, :marked, :opened, :closed, :escaped
  end
end
