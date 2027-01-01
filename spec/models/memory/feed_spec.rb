require "rails_helper"

RSpec.describe Memory::Feed, :photos, community_members: true, taking_part: true do
  def shared_memory(author, community, *resources)
    create(:memory, workspace: community, author: author, visibility: "community",
      resources: resources.presence || [ MemoryResource.new(kind: "written_reflection", body: "Words.", contributor: author) ])
  end

  def entry_for(memory, viewer) = described_class.new([ memory ], viewer: viewer).entries.first

  it "shows the author's own first words and photo, never a reflection's" do
    community = lakeside
    author = member_in(community)
    writer = member_in(community)
    memory = shared_memory(author, community)
    photo = photo_on(memory, by: author)
    memory.add_reflection(by: writer, body: "Someone else's words.")

    entry = entry_for(memory, member_in(community))

    expect(entry.words.body).to eq("Words.")
    expect(entry.photo).to eq(photo)
  end

  it "shows the photo its author chose as the cover, and says how many there are" do
    community = lakeside
    author = member_in(community)
    memory = memory_with("The dock", "The boathouse", "The bell", community: community, author: author)
    photo_described(memory, "The bell").update!(cover: true)

    entry = entry_for(memory, member_in(community))

    expect(entry.photo.alt_text).to eq("The bell")
    expect(entry.photo_count).to eq(3)
  end

  it "shows no words when the author wrote none, even under someone else's reflection" do
    community = lakeside
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community",
      resources: [ MemoryResource.new(kind: "photo", alt_text: "A pier", contributor: author,
        photo: { io: StringIO.new(jpeg_with_location), filename: "pier.jpg", content_type: "image/jpeg" }) ])
    memory.add_reflection(by: member_in(community), body: "Someone else's words.")

    entry = entry_for(memory, member_in(community))

    expect(entry.words).to be_nil
    expect(entry.photo.alt_text).to eq("A pier")
  end

  it "shows no words when they only place a photo, which it finds out without looking one up, and keeps their warning" do
    community = lakeside
    author = member_in(community)
    memory = shared_memory(author, community)
    photo = photo_on(memory, by: author)
    marker = %(<action-text-attachment sgid="#{photo.attachable_sgid}" content-type="#{WrittenWords::MARKER}"></action-text-attachment>)
    words = memory.resources.find(&:kind_written_reflection?)
    words.update!(words: marker, content_warning: "Grief")

    entry = entry_for(memory, member_in(community))

    expect(entry).to have_attributes(words: nil, photo: photo, warning: "Grief")
    written = MemoryResource.find(words.id)
    written.words.body
    expect(count_queries_touching("memory_resources") { written.body }).to eq(0)
  end

  it "counts only the reflections and comments the viewer may see" do
    community = lakeside
    author = member_in(community)
    viewer = member_in(community)
    blocker = member_in(community)
    memory = shared_memory(author, community)
    memory.add_reflection(by: member_in(community), body: "Seen.")
    memory.add_reflection(by: member_in(community), body: "Hidden by moderation.").hide!
    Comment.create!(commentable: memory, author: member_in(community), body: "Seen too.")
    Comment.create!(commentable: memory, author: blocker, body: "From someone who blocked the viewer.")
    Block.create!(workspace: community, blocker: blocker, blocked: viewer)

    entry = entry_for(memory, viewer)

    expect([ entry.reflection_count, entry.comment_count ]).to eq([ 1, 1 ])
    expect(entry_for(memory, author)).to have_attributes(reflection_count: 1, comment_count: 2)
  end

  it "carries a content warning instead of what it covers" do
    community = lakeside
    author = member_in(community)
    memory = shared_memory(author, community,
      MemoryResource.new(kind: "written_reflection", body: "Hard words.", content_warning: "Grief", contributor: author))

    expect(entry_for(memory, member_in(community)).warning).to eq("Grief")
  end

  it "is empty for an empty page" do
    expect(described_class.new([], viewer: create(:user))).to be_empty
  end
end
