require "rails_helper"
require Rails.root.join("db/migrate/20261130120000_move_written_words_into_rich_text")

RSpec.describe MoveWrittenWordsIntoRichText, community_members: true do
  # A part as the app stored written words before rich text: plain, encrypted, in body.
  def legacy_part(memory, body)
    MemoryResource.where(memory: memory).delete_all
    described_class::Part.create!(memory_id: memory.id, contributor_id: memory.author_id, kind: "written_reflection", body: body,
      created_at: Time.current, updated_at: Time.current)
  end

  it "moves written words into encrypted rich text, leaves captions, and puts the words back on the way down" do
    migration = described_class.new.tap { |m| m.verbose = false }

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

RSpec.describe MoveWrittenWordsIntoRichText, "edges", community_members: true do
  def legacy_part(body, author:, community:)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    MemoryResource.where(memory: memory).delete_all
    described_class::Part.create!(memory_id: memory.id, contributor_id: author.id, kind: "written_reflection", body: body,
      created_at: Time.current, updated_at: Time.current)
  end

  def raw(sql) = ActiveRecord::Base.connection.select_value(sql)

  it "leaves the old column empty and only ciphertext in the new one, and runs twice to the same end" do
    migration = described_class.new.tap { |m| m.verbose = false }
    community = lakeside
    author = member_in(community)

    part = legacy_part("The regatta.", author:, community:)

    migration.up
    migration.up

    expect(raw("SELECT body FROM memory_resources WHERE id = #{part.id}")).to be_nil
    expect(raw("SELECT COUNT(*) FROM action_text_rich_texts WHERE record_type = 'MemoryResource' AND record_id = #{part.id}")).to eq(1)
    stored = raw("SELECT body FROM action_text_rich_texts WHERE record_type = 'MemoryResource' AND record_id = #{part.id}")
    expect(stored).not_to include("regatta")
    expect(JSON.parse(stored)).to include("p", "h")
  end

  it "leaves a blank body as it was, with no empty words made from it" do
    migration = described_class.new.tap { |m| m.verbose = false }
    community = lakeside
    author = member_in(community)

    part = legacy_part("", author:, community:)

    migration.up

    expect(described_class::Part.find(part.id).body).to eq("")
    expect(described_class::Words.where(record_type: "MemoryResource", record_id: part.id)).to be_empty
  end

  it "flattens formatting on the way down, keeping the words and their paragraphs, and drops words whose part is gone" do
    migration = described_class.new.tap { |m| m.verbose = false }
    community = lakeside
    author = member_in(community)

    part = legacy_part("unused", author:, community:)
    migration.up
    MemoryResource.find(part.id).update!(words: "<p>The <strong>regatta</strong>, <a href='https://club.example/'>photos</a>.</p>" \
                                                "<ul><li>Oars</li><li>Soup</li></ul><blockquote><p>Square blades.</p></blockquote>")
    orphan = described_class::Words.create!(record_type: "MemoryResource", record_id: 0, name: "words", body: "<p>Gone.</p>")

    migration.down

    expect(described_class::Part.find(part.id).body).to eq("The regatta, photos.\n\nOars\n\nSoup\n\nSquare blades.")
    expect(described_class::Words.exists?(orphan.id)).to be(false)
  end
end
