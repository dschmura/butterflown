class StoredFile < ApplicationRecord
  # What is said in a recording, as text its owner writes or fills from its captions, read by whoever may see the recording.
  # See /docs/developer/stored-files.
  module Transcript
    extend ActiveSupport::Concern

    class NotTranscribable < StandardError; end

    # A transcript is drawn inside its recording's figure, so a file in it could hold the recording itself.
    MEDIA = "action-text-attachment, img, picture, video, audio, embed, object, iframe, svg"

    included do
      has_rich_text :transcript, encrypted: true
      validate :transcript_holds_words_alone, if: -> { association(:rich_text_transcript).loaded? && rich_text_transcript&.changed? }
    end

    def transcript? = transcript.to_plain_text.present?

    def write_transcript!(html, by:)
      raise NotOwner unless owner && by == owner
      raise NotTranscribable, "stored file #{id} is not a recording" unless recording?

      update!(transcript: html)
    end

    # In place of whatever the transcript held.
    def fill_transcript!(caption, by:)
      raise NotTranscribable, "stored file #{caption.id} is no ready caption of #{id}" unless caption.kind == "caption" && caption.parent_id == id && caption.state == "ready"

      write_transcript!(spoken_html(CaptionCleaning.spoken_in(caption.file.download)), by:)
    end

    private

    def spoken_html(paragraphs)
      escape = ERB::Util.method(:html_escape)
      paragraphs.map { |speaker, words| "<p>#{"<strong>#{escape.(speaker)}:</strong> " if speaker}#{escape.(words)}</p>" }.join
    end

    def transcript_holds_words_alone
      errors.add(:transcript, :holds_media) if transcript.body&.fragment&.find_all(MEDIA)&.any?
    end
  end
end
