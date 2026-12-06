class MoveCommentWordsIntoRichText < ActiveRecord::Migration[8.2]
  # A comment's plain body moves into encrypted rich text and the column goes; down puts the words back as plain
  # text, formatting flattened and files dropped. See /docs/developer/comments.
  class Comment < ActiveRecord::Base
    self.table_name = "comments"
    encrypts :body
  end

  # The rows ActionText::EncryptedRichText reads: its body, stored as HTML and encrypted the same way.
  class Words < ActiveRecord::Base
    self.table_name = "action_text_rich_texts"
    encrypts :body
  end

  def up
    Comment.reset_column_information
    Comment.find_each do |comment|
      next if Words.exists?(record_type: "Comment", record_id: comment.id, name: "words")

      html = comment.body.to_s.split(/\n{2,}/).map { |paragraph| "<p>#{ERB::Util.html_escape(paragraph).gsub("\n", '<br>')}</p>" }.join
      Words.create!(record_type: "Comment", record_id: comment.id, name: "words", body: html)
    end
    remove_column :comments, :body
  end

  def down
    add_column :comments, :body, :text
    Comment.reset_column_information
    Words.where(record_type: "Comment", name: "words").find_each do |words|
      Comment.find_by(id: words.record_id)&.update_columns(body: plain(words.body.to_s))
      words.destroy!
    end
    Comment.where(body: nil).find_each { |comment| comment.update_columns(body: "") }
    change_column_null :comments, :body, false
  end

  private

  # Paragraphs, list items and quotes become blank-line-separated text again; a line break, a newline.
  def plain(html)
    blocks = html.gsub(%r{<br\s*/?>}i, "\n").gsub(%r{</(p|li|blockquote)>}i, "\\0\n\n")
    Nokogiri::HTML5.fragment(blocks).text.gsub(/\n{3,}/, "\n\n").strip
  end
end
