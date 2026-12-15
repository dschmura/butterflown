# Words written as encrypted rich text, holding only the images, PDFs and audio their writer uploaded through the
# community's route. A written part's and a comment's. See /docs/developer/memories.
module WrittenWords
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

  # Plain text as words: paragraphs on blank lines, a single newline kept as a line break, everything escaped.
  def self.from_plain(text) = text.split(/\n{2,}/).map { |paragraph| "<p>#{ERB::Util.html_escape(paragraph).gsub("\n", '<br>')}</p>" }.join

  # Refused as they are assigned: Action Text reads an attached blob's file while it validates, before a
  # refusal there could stop it.
  module Assigning
    def words=(html)
      fragment = Nokogiri::HTML5.fragment(html.to_s)
      refused = fragment.css(REFUSED).to_a + fragment.css(ActionText::Attachment.tag_name).reject do |node|
        WrittenWords.uploaded_for_words?(ActionText::Attachable.from_attachable_sgid(node["sgid"].to_s))
      rescue ActiveRecord::RecordNotFound
        false
      end
      @words_held_attachment = refused.any?
      refused.each(&:remove)
      super(fragment.to_html)
    end
  end

  # Outside RichTextImage::EditorUrl, which hands the editor each image at a stock route: a file in the words keeps its
  # community's address, since the stock routes refuse it.
  module EditorUrl
    def to_editor_attachment!
      address = node["url"]
      super.tap do
        node["url"] = address if attachable.is_a?(ActiveStorage::Blob) && attachable.metadata[UPLOADED_BY].present?
      end
    end
  end

  included do
    has_rich_text :words, encrypted: true
    prepend Assigning
  end

  # The words alone, for excerpts: Action Text's plain text would name each file, and a file's name could name an
  # anonymous author.
  def plain_words
    fragment = Nokogiri::HTML5.fragment(words.body&.to_html.to_s)
    fragment.css(ActionText::Attachment.tag_name).each(&:remove)
    ActionText::Content.new(fragment.to_html).to_plain_text
  end

  private

  # Only the writer's own uploads: a file is never moved into someone else's words.
  def words_hold_no_attachments
    others = words.body&.attachables.to_a.any? { |file| !file.is_a?(ActiveStorage::Blob) || file.metadata[UPLOADED_BY] != words_writer_id }
    errors.add(:words, :attachment) if @words_held_attachment || others
  end

  def words_present
    errors.add(:words, :blank) if words.blank?
  end
end
