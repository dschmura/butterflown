class MoveWrittenWordsIntoRichText < ActiveRecord::Migration[8.2]
  # Written words move from body into encrypted rich text, one part per transaction; body stays for photo
  # captions, and down puts the words back as plain text, formatting flattened. See /docs/developer/memories.
  class Part < ActiveRecord::Base
    self.table_name = "memory_resources"
    encrypts :body
  end

  # The rows ActionText::EncryptedRichText reads: its body, stored as HTML and encrypted the same way.
  class Words < ActiveRecord::Base
    self.table_name = "action_text_rich_texts"
    encrypts :body
  end

  def up
    Part.where(kind: "written_reflection").where.not(body: nil).find_each do |part|
      next if part.body.blank?

      Part.transaction do
        html = part.body.split(/\n{2,}/).map { |paragraph| "<p>#{ERB::Util.html_escape(paragraph).gsub("\n", '<br>')}</p>" }.join
        Words.create!(record_type: "MemoryResource", record_id: part.id, name: "words", body: html)
        part.update_columns(body: nil)
      end
    end
  end

  def down
    Words.where(record_type: "MemoryResource", name: "words").find_each do |words|
      Part.transaction do
        Part.find_by(id: words.record_id)&.update!(body: plain(words.body.to_s))
        words.destroy!
      end
    end
  end

  private

  # Paragraphs, list items and quotes become blank-line-separated text again; a line break, a newline.
  def plain(html)
    blocks = html.gsub(%r{<br\s*/?>}i, "\n").gsub(%r{</(p|li|blockquote)>}i, "\\0\n\n")
    Nokogiri::HTML5.fragment(blocks).text.gsub(/\n{3,}/, "\n\n").strip
  end
end
