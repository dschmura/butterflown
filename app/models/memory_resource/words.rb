class MemoryResource < ApplicationRecord
  # A written part's words, as encrypted rich text, and never an attachment or image: photos are parts of their own.
  # A photo's caption stays plain in body. See /docs/developer/memories.
  module Words
    extend ActiveSupport::Concern

    REFUSED = "action-text-attachment, img, picture, figure, video, audio, iframe, object, embed, svg".freeze

    # Refused as they are assigned: Action Text reads an attached blob's file while it validates, before a
    # refusal there could stop it.
    module Assigning
      def words=(html)
        fragment = Nokogiri::HTML5.fragment(html.to_s)
        refused = fragment.css(REFUSED)
        @words_held_attachment = refused.any?
        refused.each(&:remove)
        super(fragment.to_html)
      end
    end

    included do
      has_rich_text :words, encrypted: true
      prepend Assigning

      before_validation :take_plain_body_into_words, if: :kind_written_reflection?
      validate :words_hold_no_attachments, if: :kind_written_reflection?
      validate :words_present, if: :kind_written_reflection?
    end

    class_methods do
      # A form's parts, with body kept for photo captions only: written words come in as words.
      def captions_only(parts)
        parts.transform_values { |attrs| attrs.key?("words") || attrs["kind"] == "written_reflection" ? attrs.except("body") : attrs }
      end
    end

    # A written part reads as its plain words wherever text is excerpted; a photo's caption is its body.
    def body
      kind_written_reflection? && words.present? ? words.to_plain_text : super
    end

    private

    # The seeds hand a new written part plain text, which becomes its words. Otherwise body is dropped, so it can
    # never replace the words or hide their refusal.
    def take_plain_body_into_words
      plain = read_attribute(:body)
      return if plain.nil?

      write_attribute(:body, nil)
      return if persisted? || words.present?

      self.words = plain.split(/\n{2,}/).map { |paragraph| "<p>#{ERB::Util.html_escape(paragraph).gsub("\n", '<br>')}</p>" }.join
    end

    def words_hold_no_attachments
      errors.add(:words, :attachment) if @words_held_attachment
    end

    def words_present
      errors.add(:words, :blank) if words.blank?
    end
  end
end
