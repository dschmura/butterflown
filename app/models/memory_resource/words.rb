class MemoryResource < ApplicationRecord
  # A written part's words, as encrypted rich text with the editor's few formats, and never an attachment or image:
  # photos are parts of their own. A photo's caption stays plain in body. See /docs/developer/memories.
  module Words
    extend ActiveSupport::Concern

    TAGS = %w[p br strong em ul ol li blockquote a].freeze
    RENAMED = { "b" => "strong", "i" => "em" }.freeze
    LINK_SCHEMES = %w[http https mailto].freeze
    # A private archive's links never tell the other site where the reader came from.
    LINK_REL = "nofollow noopener noreferrer ugc".freeze
    REFUSED = "action-text-attachment, img, picture, figure, video, audio, iframe, object, embed, svg".freeze

    # Keeps the editor's formats and their text; drops every other tag but keeps its words, and every attribute but
    # a safe link's href.
    class Scrubber < Loofah::Scrubber
      def initialize
        super
        @direction = :bottom_up
      end

      def scrub(node)
        return unless node.element?
        return node.remove if %w[script style template].include?(node.name)

        node.name = RENAMED.fetch(node.name, node.name)
        return node.replace(node.children) unless TAGS.include?(node.name)

        href = node["href"] if node.name == "a"
        node.attribute_nodes.each(&:remove)
        return unless node.name == "a"
        return node.replace(node.children) unless safe_link?(href)

        node["href"] = href
        node["rel"] = LINK_REL
      end

      private

      def safe_link?(href)
        LINK_SCHEMES.include?(URI.parse(href.to_s.strip).scheme&.downcase)
      rescue URI::InvalidURIError
        false
      end
    end

    # Scrubbed as they are assigned: Action Text would otherwise read an attachment's blob into embeds while it
    # validates, before the refusal below could stop it.
    module Assigning
      def words=(html)
        html = html.to_s
        @words_held_attachment = Nokogiri::HTML5.fragment(html).at_css(REFUSED).present?
        super(Loofah.fragment(html).scrub!(Scrubber.new).to_html)
      end
    end

    included do
      has_rich_text :words, encrypted: true
      prepend Assigning

      before_validation :take_plain_body_into_words, if: :kind_written_reflection?
      validate :words_hold_no_attachments, if: :kind_written_reflection?
      validate :words_present, if: :kind_written_reflection?
    end

    # A written part reads as its plain words wherever text is excerpted; a photo's caption is its body.
    def body
      kind_written_reflection? && words.present? ? words.to_plain_text : super
    end

    # The words to show, scrubbed again on the way out. Not rendered through Action Text, whose sanitizer
    # drops rel and whose partials render attachments.
    def words_html
      Loofah.fragment(words&.body&.to_html.to_s).scrub!(Scrubber.new).to_html.html_safe # rubocop:disable Rails/OutputSafety
    end

    private

    # Older callers and the seeds hand a written part plain text; it becomes the words, escaped and in paragraphs.
    def take_plain_body_into_words
      plain = read_attribute(:body)
      return if plain.nil?

      self.words = plain.split(/\n{2,}/).map { |paragraph| "<p>#{ERB::Util.html_escape(paragraph).gsub("\n", '<br>')}</p>" }.join
      write_attribute(:body, nil)
    end

    def words_hold_no_attachments
      errors.add(:words, :attachment) if @words_held_attachment
    end

    def words_present
      errors.add(:words, :blank) if words.blank? || words.to_plain_text.strip.empty?
    end
  end
end
