require "rails_helper"

RSpec.describe Memory::Reflecting, :photos, type: :model, community_members: true, taking_part: true do
  def reflecting(writer:, memory:) = described_class.new(memory: memory, writer: writer)

  it "saves the writer's words and photos together, credited to them" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta." } ], visibility: "community").tap(&:save!)

    draft = reflecting(writer:, memory:)
    draft.own_resources_attributes = { "0" => { "kind" => "written_reflection", "body" => "I steered." },
                                       "1" => { "kind" => "photo", "photo" => jpeg_upload, "alt_text" => "The cox's seat" },
                                       "2" => { "kind" => "photo", "body" => "", "alt_text" => "" } }

    expect(draft.save).to be(true)
    parts = memory.resources.where(contributor: writer).order(:id)
    expect(parts.map(&:kind)).to eq(%w[written_reflection photo])
    expect(parts.first).to be_reflection
    expect(parts.second.alt_text).to eq("The cox's seat")
  end

  it "needs words, and keeps nothing when any part is refused" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta." } ], visibility: "community").tap(&:save!)

    draft = reflecting(writer:, memory:)
    draft.own_resources_attributes = { "0" => { "kind" => "written_reflection", "body" => "" },
                                       "1" => { "kind" => "photo", "photo" => jpeg_upload, "alt_text" => "The boathouse" } }

    expect(draft.save).to be(false)
    expect(draft.words.errors).to be_added(:words, :blank)
    expect(memory.resources.where(contributor: writer)).to be_empty
  end

  it "refuses more than ten photos at once" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta." } ], visibility: "community").tap(&:save!)

    draft = reflecting(writer:, memory:)
    photos = (1..11).to_h { |n| [ n.to_s, { "kind" => "photo", "photo" => jpeg_upload, "alt_text" => "Photo #{n}" } ] }
    draft.own_resources_attributes = { "0" => { "kind" => "written_reflection", "body" => "So many." }, **photos }

    expect(draft.save).to be(false)
    expect(draft.errors.full_messages).to eq([ "Add up to 10 photos at a time; save, then add the rest." ])
  end

  it "changes only the writer's own parts, never the author's or another writer's" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta." } ], visibility: "community").tap(&:save!)

    other = member_in(community)
    theirs = memory.add_reflection(by: other, body: "Someone else's.")
    mine = memory.add_reflection(by: writer, body: "Mine.")
    authors = memory.own_parts.first
    draft = reflecting(writer:, memory:)
    draft.own_resources_attributes = { "0" => { "id" => mine.id.to_s, "words" => "Mine, better." },
                                       "1" => { "id" => theirs.id.to_s, "_destroy" => "1" },
                                       "2" => { "id" => authors.id.to_s, "words" => "Taken over." } }

    expect(draft.save).to be(true)
    expect(mine.reload.body).to eq("Mine, better.")
    expect(theirs.reload.body).to eq("Someone else's.")
    expect(authors.reload.body).to eq("The regatta.")
  end

  it "removes a photo of theirs, and on delete takes their words, their photos and the comments under it" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta." } ], visibility: "community").tap(&:save!)

    mine = memory.add_reflection(by: writer, body: "Mine.")
    photo = photo_on(memory, by: writer)
    Comment.create!(commentable: mine, author: author, body: "Lovely.")
    draft = reflecting(writer:, memory:)
    draft.own_resources_attributes = { "1" => { "id" => photo.id.to_s, "_destroy" => "1" } }
    expect(draft.save).to be(true)
    expect(MemoryResource.exists?(photo.id)).to be(false)

    photo_on(memory, by: writer)
    reflecting(writer:, memory:).destroy!

    expect(memory.resources.where(contributor: writer)).to be_empty
    expect(Comment.where(commentable: mine)).to be_empty
    expect(memory.reload.own_parts.map(&:body)).to eq([ "The regatta." ])
  end

  it "reads as new until the writer has words on the memory" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta." } ], visibility: "community").tap(&:save!)

    expect(reflecting(writer:, memory:)).not_to be_persisted
    memory.add_reflection(by: writer, body: "Mine.")

    expect(reflecting(writer:, memory:)).to be_persisted
    expect(reflecting(writer:, memory:).words.body).to eq("Mine.")
  end

  it "refuses a chosen photo deleted while the rest was being checked, keeping what was written" do
    community = lakeside
    writer = member_in(community)
    memory = community_memory(community, member_in(community))
    photo = photo_on(community_memory(community, writer), by: writer).owned_photo
    draft = reflecting(writer:, memory:)
    draft.own_resources_attributes = { "0" => { "kind" => "written_reflection", "body" => "I steered." }, "1" => { "kind" => "photo", "photo_id" => photo.id.to_s } }
    allow(draft).to receive(:valid?).and_wrap_original { |check| check.call.tap { Photo.find(photo.id).delete_for_good } }

    expect(draft.save).to be(false)
    expect(draft.own_resources.last.errors.of_kind?(:photo, :not_in_your_photos)).to be(true)
    expect(draft.words.body).to eq("I steered.")
    expect(memory.resources.where(contributor: writer)).to be_empty
  end

  it "keeps a part's tags as they were typed when saving the rest fails part way" do
    community = lakeside
    writer = member_in(community)
    memory = community_memory(community, member_in(community))
    mine = photo_on(memory, by: writer)
    chosen = photo_on(community_memory(community, writer), by: writer).owned_photo
    draft = reflecting(writer:, memory:)
    draft.own_resources_attributes = { "0" => { "kind" => "written_reflection", "body" => "I steered." }, "1" => { "id" => mine.id.to_s, "tag_words" => "Pier", "tag_words_shown" => "" },
                                       "2" => { "kind" => "photo", "photo_id" => chosen.id.to_s } }
    allow(draft).to receive(:valid?).and_wrap_original { |check| check.call.tap { Photo.find(chosen.id).delete_for_good } }

    expect(draft.save).to be(false)
    expect(draft.own_resources.find { |part| part.id == mine.id }).to have_attributes(tag_words: "Pier", tag_words_shown: "")
    expect(mine.reload.tags).to be_empty
  end

  it "removes nothing when saving the rest fails part way" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = community.post_memory(author: author, resources: [ { kind: "written_reflection", body: "The regatta." } ], visibility: "community").tap(&:save!)

    mine = memory.add_reflection(by: writer, body: "Mine.")
    photo = photo_on(memory, by: writer)
    draft = reflecting(writer:, memory:)
    draft.own_resources_attributes = { "0" => { "id" => mine.id.to_s, "body" => "Changed." }, "1" => { "id" => photo.id.to_s, "_destroy" => "1" } }
    allow(draft.words).to receive(:save!).and_raise(ActiveRecord::RecordInvalid.new(draft.words))

    expect(draft.save).to be(false)
    expect(MemoryResource.exists?(photo.id)).to be(true)
    expect(mine.reload.body).to eq("Mine.")
  end
end
