require "rails_helper"
require Rails.root.join("db/migrate/20261130120000_move_written_words_into_rich_text")

RSpec.describe MoveWrittenWordsIntoRichText, community_members: true do
  let(:migration) { described_class.new.tap { |m| m.verbose = false } }

  # A part as the app stored written words before rich text: plain, encrypted, in body.
  def legacy_part(memory, body)
    MemoryResource.where(memory: memory).delete_all
    described_class::Part.create!(memory_id: memory.id, contributor_id: memory.author_id, kind: "written_reflection", body: body,
      created_at: Time.current, updated_at: Time.current)
  end

  it "moves written words into encrypted rich text, leaves captions, and puts the words back on the way down" do
    community = lakeside
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    part = legacy_part(memory, "First line.\nSecond <line>.\n\nNew paragraph & more.")
    caption = described_class::Part.create!(memory_id: memory.id, contributor_id: author.id, kind: "photo", body: "A caption",
      created_at: Time.current, updated_at: Time.current)

    migration.up

    moved = MemoryResource.find(part.id)
    expect(moved.read_attribute(:body)).to be_nil
    expect(moved.words.body.to_html).to eq("<p>First line.<br>Second &lt;line&gt;.</p><p>New paragraph &amp; more.</p>")
    expect(described_class::Part.find(caption.id).body).to eq("A caption")

    migration.down

    expect(described_class::Part.find(part.id).body).to eq("First line.\nSecond <line>.\n\nNew paragraph & more.")
    expect(ActionText::EncryptedRichText.where(record_type: "MemoryResource", name: "words")).to be_empty
    expect(described_class::Part.find(caption.id).body).to eq("A caption")
  end
end
