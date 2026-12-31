class MemoryResource < ApplicationRecord
  # A written part's words, or a file's: the file alone (WrittenWords). A photo's caption stays plain in body. See /docs/developer/memories.
  module Words
    extend ActiveSupport::Concern
    include ActionText::Attachable

    included do
      include WrittenWords

      # What the form calls a part it is adding, for the words to name.
      attr_accessor :place_key
      attr_reader :names_new_parts

      before_validation :take_plain_body_into_words, unless: :kind_photo?
      validate :words_hold_no_attachments, unless: :kind_photo?
      validate :words_present, if: -> { !kind_photo? && attachment_nodes.empty? }
      validate :words_are_one_file, if: :kind_file?
    end

    class_methods do
      # Drawn for one placed in words and since removed: nothing.
      def to_missing_attachable_partial_path = "memory_resources/placed_elsewhere"

      # Once what was sent with the words is saved, they name it as they do any other part.
      def name_new_parts!(parts)
        parts.select(&:names_new_parts).each do |written|
          sent = parts.select { |part| part.place_key.present? && part.persisted? && part.contributor_id == written.contributor_id }
          written.name_new_parts!(sent.index_by { |part| "#{WrittenWords::NEW_PART}#{part.place_key}" })
        end
      end

      # A form's parts, with body kept for photo captions only: written words come in as words.
      def captions_only(parts)
        parts.transform_values { |attrs| attrs.key?("words") || attrs["kind"] == "written_reflection" ? attrs.except("body") : attrs }
      end
    end

    # A written part reads as its plain words wherever text is excerpted; a photo's caption is its body.
    def body
      kind_written_reflection? && (attachment_nodes.any? || words.present?) ? plain_words : super
    end

    # Anything of their own to quote, beyond the photos and files they place.
    def quotable? = body.present? || word_file_nodes.any?

    # The photos and files these words place, in their order: named by a marker, never held. See /docs/developer/memories.
    def placed_ids = attachment_nodes.select { |node| marker?(node) }.filter_map { |marker| part_named(marker) }

    # The words cut after each block that places one of those drawn, with the ids of what goes there: never inside a list
    # or a paragraph. A marker for anything else goes without a trace.
    def words_by_place(drawn)
      blocks = Nokogiri::HTML5.fragment(words.body&.to_html.to_s).children.to_a
      blocks.slice_after { |block| ids_placed_in(block).intersect?(drawn) }.map do |run|
        ids = run.flat_map { |block| ids_placed_in(block) } & drawn
        placing = run.select { |block| markers_in(block).any? }
        placing.flat_map { |block| markers_in(block) }.each(&:remove)
        run -= placing.select { |block| emptied?(block) }
        [ (ActionText::Content.new(run.map(&:to_html).join) if run.any?), ids ]
      end
    end

    # Each once: what the same person added to the same memory, or is adding now, and only in writing, since a file's
    # words are the file.
    def markers_to_keep(markers)
      return [] unless kind_written_reflection?

      ids = markers.filter_map { |marker| part_named(marker) }
      theirs = ids.any? ? MemoryResource.where(id: ids, memory_id: memory_id, contributor_id: contributor_id, kind: %w[photo file]).ids : []
      kept = markers.select { |marker| new_part?(marker) || theirs.include?(part_named(marker)) }.uniq { |marker| part_named(marker) || marker["sgid"] }
      @names_new_parts = kept.any? { |marker| new_part?(marker) }
      kept
    end

    # One that never came is dropped. Everything else was checked as the form was saved.
    def name_new_parts!(sent)
      fragment = Nokogiri::HTML5.fragment(words.body.to_html)
      markers_in(fragment).select { |marker| new_part?(marker) }.each do |marker|
        sent.key?(marker["sgid"]) ? marker["sgid"] = sent[marker["sgid"]].attachable_sgid : marker.remove
      end
      self.words = fragment.to_html
      save!(validate: false)
    end

    # As a marker draws it anywhere but on its memory's own page: nothing.
    def to_attachable_partial_path = "memory_resources/placed_elsewhere"
    def to_editor_content_attachment_partial_path = "memory_resources/placed_in_editor"
    def attachable_content_type = WrittenWords::MARKER
    def attachable_plain_text_representation(_caption = nil) = ""

    private

    def new_part?(marker) = marker["sgid"].to_s.start_with?(WrittenWords::NEW_PART)

    def emptied?(block) = block.text.blank? && block.css(ActionText::Attachment.tag_name).none?

    def markers_in(block) = [ block, *block.css(ActionText::Attachment.tag_name) ].select { |node| node.element? && marker?(node) }

    def ids_placed_in(block) = markers_in(block).filter_map { |marker| part_named(marker) }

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
