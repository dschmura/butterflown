class MemoryResource < ApplicationRecord
  # A written part's words, or a file's: the file alone (WrittenWords). A photo's caption stays plain in body. See /docs/developer/memories.
  module Words
    extend ActiveSupport::Concern
    include ActionText::Attachable

    included do
      include WrittenWords

      before_validation :take_plain_body_into_words, unless: :kind_photo?
      validate :words_hold_no_attachments, unless: :kind_photo?
      validate :words_present, if: -> { !kind_photo? && attachment_nodes.empty? }
      validate :words_are_one_file, if: :kind_file?
    end

    class_methods do
      # A form's parts, with body kept for photo captions only: written words come in as words.
      def captions_only(parts)
        parts.transform_values { |attrs| attrs.key?("words") || attrs["kind"] == "written_reflection" ? attrs.except("body") : attrs }
      end
    end

    # A written part reads as its plain words wherever text is excerpted; a photo's caption is its body.
    def body
      kind_written_reflection? && (words.present? || word_file_nodes.any?) ? plain_words : super
    end

    # The photos and files these words place, in their order: named by a marker, never held. See /docs/developer/memories.
    def placed_ids = attachment_nodes.select { |node| marker?(node) }.filter_map { |marker| part_named(marker) }

    # Each once: what the same person added to the same memory, and only in writing, since a file's words are the file.
    def markers_to_keep(markers)
      ids = kind_written_reflection? ? markers.filter_map { |marker| part_named(marker) } : []
      theirs = ids.any? ? MemoryResource.where(id: ids, memory_id: memory_id, contributor_id: contributor_id, kind: %w[photo file]).ids : []
      markers.select { |marker| theirs.include?(part_named(marker)) }.uniq { |marker| part_named(marker) }
    end

    # As a marker draws it anywhere but on its memory's own page: nothing.
    def to_attachable_partial_path = "memory_resources/placed_elsewhere"
    def attachable_content_type = WrittenWords::MARKER
    def attachable_plain_text_representation(_caption = nil) = ""

    private

    def words_writer_id = contributor_id

    def words_are_one_file
      errors.add(:words, :attachment) if word_file_nodes.many? || plain_words.present?
    end

    # The seeds hand a new written part plain text, which becomes its words. Otherwise body is dropped, so it can
    # never replace the words or hide their refusal.
    def take_plain_body_into_words
      plain = read_attribute(:body)
      return if plain.nil?

      write_attribute(:body, nil)
      return if persisted? || words.present? || word_file_nodes.any?

      self.words = WrittenWords.from_plain(plain)
    end
  end
end
