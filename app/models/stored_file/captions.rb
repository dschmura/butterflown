class StoredFile < ApplicationRecord
  # A video's captions, one file per language, kept as child files so whoever may see the video may read them.
  # See /docs/developer/stored-files.
  module Captions
    extend ActiveSupport::Concern

    class NotCaptionable < StandardError; end

    # What an owner picks from: the tag a browser matches to its reader, and the language's own name for itself.
    LANGUAGES = {
      "ar" => "العربية", "bn" => "বাংলা", "bg" => "Български", "ca" => "Català", "zh-Hans" => "简体中文", "zh-Hant" => "繁體中文",
      "hr" => "Hrvatski", "cs" => "Čeština", "da" => "Dansk", "nl" => "Nederlands", "en" => "English", "en-GB" => "English (United Kingdom)",
      "en-US" => "English (United States)", "et" => "Eesti", "fil" => "Filipino", "fi" => "Suomi", "fr" => "Français", "fr-CA" => "Français (Canada)",
      "de" => "Deutsch", "el" => "Ελληνικά", "gu" => "ગુજરાતી", "he" => "עברית", "hi" => "हिन्दी", "hu" => "Magyar", "is" => "Íslenska",
      "id" => "Bahasa Indonesia", "ga" => "Gaeilge", "it" => "Italiano", "ja" => "日本語", "ko" => "한국어", "lv" => "Latviešu", "lt" => "Lietuvių",
      "ms" => "Bahasa Melayu", "nb" => "Norsk bokmål", "fa" => "فارسی", "pl" => "Polski", "pt" => "Português", "pt-BR" => "Português (Brasil)",
      "pa" => "ਪੰਜਾਬੀ", "ro" => "Română", "ru" => "Русский", "sr" => "Српски", "sk" => "Slovenčina", "sl" => "Slovenščina", "so" => "Soomaali",
      "es" => "Español", "es-MX" => "Español (México)", "sw" => "Kiswahili", "sv" => "Svenska", "ta" => "தமிழ்", "te" => "తెలుగు", "th" => "ไทย",
      "tr" => "Türkçe", "uk" => "Українська", "ur" => "اردو", "vi" => "Tiếng Việt", "cy" => "Cymraeg"
    }.freeze

    def captions = children.where(kind: "caption").order(:id)

    # A caption's own, as its owner picked it.
    def language = edits.to_h["language"]

    def captionable? = kind == "video" && state == "ready"

    # Shown from the start, since its owner chose to add it; the earlier one in its language goes once this is ready.
    def replace_caption!(upload:, language:, by:)
      raise NotOwner unless owner && by == owner
      raise NotCaptionable, "#{language.inspect} is not a language captions come in" unless LANGUAGES.key?(language)

      child = nil
      with_lock do
        raise NotCaptionable, "stored file #{id} is not a ready video" unless captionable?

        child = StoredFile.create_sealed!(upload, parent: self, kind: "caption", workspace:, uploader: by, state: "processing",
                                          label: LANGUAGES.fetch(language), edits: { "language" => language, "shown" => true })
        ProcessJob.perform_later(child, child.revision)
      end
      child
    rescue StandardError
      child&.release_unstored
      raise
    end

    # A caption with no language is shown only once its owner names one, since a browser announces a track by it.
    def show_caption!(shown, by:, language: nil)
      raise NotOwner unless owner && by == owner

      with_lock do
        named = shown == true && self.language.nil?
        raise NotCaptionable, "#{language.inspect} is not a language captions come in" if named && !LANGUAGES.key?(language)

        self.label = LANGUAGES.fetch(language) if named
        update!(edits: edits.merge("shown" => shown == true).merge(named ? { "language" => language } : {}))
      end
    end
  end
end
