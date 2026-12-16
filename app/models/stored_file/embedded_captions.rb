class StoredFile < ApplicationRecord
  # The text subtitles inside an uploaded video, kept as captions hidden until its owner shows them, since cleaning drops
  # them from the video. One that cannot be read never fails the video. See /docs/developer/stored-files.
  module EmbeddedCaptions
    extend ActiveSupport::Concern

    # What the media tools may decode and write as WebVTT; DVD and Blu-ray subtitles are pictures.
    TEXT_CODECS = %w[mov_text subrip srt webvtt].freeze
    # Each is another pass over the file on the one video worker.
    MOST = 10
    # A container's three-letter language, as the tag captions come in.
    LANGUAGES_BY_CODE = {
      "ara" => "ar", "ben" => "bn", "bul" => "bg", "cat" => "ca", "hrv" => "hr", "cze" => "cs", "ces" => "cs", "dan" => "da", "dut" => "nl", "nld" => "nl",
      "eng" => "en", "est" => "et", "fil" => "fil", "fin" => "fi", "fre" => "fr", "fra" => "fr", "ger" => "de", "deu" => "de", "gre" => "el", "ell" => "el",
      "guj" => "gu", "heb" => "he", "hin" => "hi", "hun" => "hu", "ice" => "is", "isl" => "is", "ind" => "id", "gle" => "ga", "ita" => "it", "jpn" => "ja",
      "kor" => "ko", "lav" => "lv", "lit" => "lt", "may" => "ms", "msa" => "ms", "nob" => "nb", "per" => "fa", "fas" => "fa", "pol" => "pl", "por" => "pt",
      "pan" => "pa", "rum" => "ro", "ron" => "ro", "rus" => "ru", "srp" => "sr", "slo" => "sk", "slk" => "sk", "slv" => "sl", "som" => "so", "spa" => "es",
      "swa" => "sw", "swe" => "sv", "tam" => "ta", "tel" => "te", "tha" => "th", "tur" => "tr", "ukr" => "uk", "urd" => "ur", "vie" => "vi", "wel" => "cy", "cym" => "cy"
    }.freeze

    # A caption that came inside its video, not one its owner added.
    def embedded? = edits.to_h.key?("track")

    private

    # Once for each video, so a caption its owner removed or showed stays so when the video is cleaned again.
    def keep_embedded_captions(source_path)
      return unless kind == "video" && !edits.to_h["captions_read"] && workspace_limit(:caption, :size)

      found = text_subtitles(source_path).filter_map { |track, language| [ track, language, subtitle_words(source_path, track) ] }.select(&:last)
      return if found.empty?

      with_lock do
        next if edits.to_h["captions_read"]

        update!(edits: edits.to_h.merge("captions_read" => true))
        labels = found.filter_map(&:second).tally.keys.index_with(0)
        found.each { |track, language, words| keep_embedded_caption(track, language, words, nth: language && labels[language] += 1) }
      end
    rescue StandardError => error
      captions_failed(error)
    end

    def keep_embedded_caption(track, language, words, nth:)
      label = [ Captions::LANGUAGES.fetch(language), (nth if nth > 1) ].compact.join(" ") if language
      child = StoredFile.create_sealed!(StringIO.new(words), parent: self, kind: "caption", workspace:, uploader:, state: "processing", original_removed_at:,
                                        label:, edits: { "language" => language, "track" => track, "shown" => false }.compact)
      ProcessJob.perform_later(child, child.revision)
    end

    # [track, language], each track an ordinal among the subtitle streams, as ffmpeg's map counts them.
    def text_subtitles(source_path)
      MediaCleaning.streams_of(MediaTools.probe(source_path), "subtitle").each_with_index
                   .select { |stream, _| TEXT_CODECS.include?(stream["codec_name"]) }.first(MOST)
                   .map { |stream, track| [ track, LANGUAGES_BY_CODE[(stream["tags"].is_a?(Hash) ? stream["tags"]["language"] : nil).to_s.downcase] ] }
    end

    # Cleaned here as well as by its own job, so a track with nothing to read makes no file that fails; nil for one.
    def subtitle_words(source_path, track)
      Tempfile.create([ "subtitles", ".vtt" ], binmode: true) do |written|
        MediaTools.ffmpeg(source_path, written.path, [ "-map", "0:s:#{track}", *MediaCleaning::STRIPPING, "-f", "webvtt" ])
        next if File.zero?(written.path) || File.size(written.path) > limit_for_captions

        CaptionCleaning.clean(written).then { |cleaned| cleaned.bytes if cleaned.bytes.bytesize <= limit_for_captions }
      end
    rescue Cleaning::Refused => refusal
      captions_failed(refusal)
    end

    def limit_for_captions = workspace_limit(:caption, :size)

    def captions_failed(error)
      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: id }, source: "stored_file.captions")
      nil
    end
  end
end
