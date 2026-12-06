require "rails_helper"
require Rails.root.join("db/migrate/20261206120000_move_comment_words_into_rich_text")

RSpec.describe MoveCommentWordsIntoRichText, community_members: true do
  # Down first, so the table is as the app had it before rich text; each example ends migrated up again.
  it "moves each comment's plain words into encrypted rich text, drops the old column, and puts them back on the way down" do
    migration = described_class.new.tap { |m| m.verbose = false }
    community = lakeside
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    migration.down
    described_class::Comment.reset_column_information
    legacy = described_class::Comment.create!(memory_id: memory.id, commentable_type: "Memory", commentable_id: memory.id,
      author_id: author.id, body: "First line.\nSecond <line>.\n\nNew paragraph & more.", created_at: Time.current, updated_at: Time.current)

    migration.up
    moved = ::Comment.find(legacy.id)
    stored = stored_value("SELECT body FROM action_text_rich_texts WHERE record_type = 'Comment' AND record_id = #{legacy.id}")

    expect(::Comment.column_names).not_to include("body")
    expect(moved.words.body.to_html).to eq("<p>First line.<br>Second &lt;line&gt;.</p><p>New paragraph &amp; more.</p>")
    expect(stored).not_to include("Second")
    migration.down
    described_class::Comment.reset_column_information
    expect(described_class::Comment.find(legacy.id).body).to eq("First line.\nSecond <line>.\n\nNew paragraph & more.")
    expect(ActionText::EncryptedRichText.where(record_type: "Comment")).to be_empty
  ensure
    migration.up
    ::Comment.reset_column_information
  end
end
