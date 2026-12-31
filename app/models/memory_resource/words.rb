class MemoryResource < ApplicationRecord
  # A written part's words, or a file's: the file alone (WrittenWords). A photo's caption stays plain in body. See /docs/developer/memories.
  module Words
    extend ActiveSupport::Concern

    included do
      include WrittenWords

      before_validation :take_plain_body_into_words, unless: :kind_photo?
      validate :words_hold_no_attachments, unless: :kind_photo?
      validate :words_present, if: -> { !kind_photo? && word_file_nodes.empty? }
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
