class MemoryResource < ApplicationRecord
  # A written part's words, as encrypted rich text, holding the images, PDFs and audio its writer uploaded for
  # them. A photo's caption stays plain in body. See /docs/developer/memories.
  module Words
    extend ActiveSupport::Concern

    AUDIO_TYPES = %w[audio/mpeg audio/mp4 audio/x-m4a audio/aac audio/wav audio/x-wav audio/ogg audio/webm audio/flac].freeze
    FILE_TYPES = (ApplicationRecord::IMAGE_CONTENT_TYPES + %w[application/pdf] + AUDIO_TYPES).freeze
    MAX_BYTES = 10.megabytes
    MAX_AUDIO_BYTES = 25.megabytes
    # Set by the community's upload route alone, never taken from the browser.
    UPLOADED_BY = "word_upload_by".freeze
    REFUSED = "img, picture, figure, video, audio, iframe, object, embed, svg".freeze

    def self.max_bytes_for(content_type) = AUDIO_TYPES.include?(content_type) ? MAX_AUDIO_BYTES : MAX_BYTES

    # A file made by the community's upload route, of a type the words take, whose upload finished.
    def self.uploaded_for_words?(blob)
      blob.is_a?(ActiveStorage::Blob) && blob.metadata[UPLOADED_BY].present? && FILE_TYPES.include?(blob.content_type) &&
        blob.service.exist?(blob.key)
    end

    # Refused as they are assigned: Action Text reads an attached blob's file while it validates, before a
    # refusal there could stop it.
    module Assigning
      def words=(html)
        fragment = Nokogiri::HTML5.fragment(html.to_s)
        refused = fragment.css(REFUSED).to_a + fragment.css(ActionText::Attachment.tag_name).reject do |node|
          Words.uploaded_for_words?(ActionText::Attachable.from_attachable_sgid(node["sgid"].to_s))
        rescue ActiveRecord::RecordNotFound
          false
        end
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

    # Only the writer's own uploads: a file is never moved into someone else's words.
    def words_hold_no_attachments
      others = words.body&.attachables.to_a.any? { |file| !file.is_a?(ActiveStorage::Blob) || file.metadata[UPLOADED_BY] != contributor_id }
      errors.add(:words, :attachment) if @words_held_attachment || others
    end

    def words_present
      errors.add(:words, :blank) if words.blank?
    end
  end
end
