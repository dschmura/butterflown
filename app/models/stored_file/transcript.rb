class StoredFile < ApplicationRecord
  # See /docs/developer/files-captions.
  module Transcript
    extend ActiveSupport::Concern

    class NotTranscribable < StandardError; end

    # A transcript is drawn inside its recording's figure, so a file in it could hold the recording itself.
    MEDIA = "action-text-attachment, img, picture, video, audio, embed, object, iframe, svg"

    # Eight speakers a second for the longest video, so only a caption file made to be slow meets it.
    PARAGRAPHS = 5_000
    # Characters of HTML; half an hour of speech is about 30,000.
    LENGTH = 500_000

    included do
      has_rich_text :transcript, encrypted: true
      validate :transcript_holds_words_alone, if: -> { association(:rich_text_transcript).loaded? && rich_text_transcript&.changed? }

      # Here, since has_rich_text puts its own on the class.
      def transcript?
        load_with_others(:rich_text_transcript) { |stored_file| stored_file.recording? && stored_file.state == "ready" }
        rich_text_transcript.present?
      end
    end

    def write_transcript!(html, by:)
      raise NotOwner unless owner && by == owner
      raise NotTranscribable, "stored file #{id} is not a recording" unless recording?

      update!(transcript: settled_or_as_written(html))
    end

    def fill_transcript!(caption, by:)
      raise NotTranscribable, "stored file #{caption.id} is no ready caption of #{id}" unless caption.kind == "caption" && caption.parent_id == id && caption.state == "ready"

      write_transcript!(spoken_html(CaptionCleaning.spoken_in(caption.file.download).first(PARAGRAPHS)), by:)
    end

    private

    # What never settles goes to the validation as it came, which refuses it.
    def settled_or_as_written(html)
      SettledRichText.of(html).to_html
    rescue SettledRichText::Unsettled
      html
    end

    def spoken_html(paragraphs)
      escape = ERB::Util.method(:html_escape)
      paragraphs.map { |speaker, words| "<p>#{"<strong>#{escape.(speaker)}:</strong> " if speaker}#{escape.(words)}</p>" }.join
    end

    def transcript_holds_words_alone
      html = transcript.body&.to_html.to_s
      return errors.add(:transcript, :too_long) if html.length > LENGTH

      settled = SettledRichText.of(html)
      errors.add(:transcript, :holds_media) if settled.find_all(MEDIA).any?
      errors.add(:transcript, :unreadable) if errors[:transcript].empty? && settled.to_html != html
    rescue SettledRichText::Unsettled
      errors.add(:transcript, :unreadable)
    end
  end
end
