require "rails_helper"

RSpec.describe Memory::Reading, community_members: true do
  def shared_memory(author, community)
    create(:memory, workspace: community, author: author, visibility: "community",
      resources: [ MemoryResource.new(kind: "written_reflection", body: "The author's words.", contributor: author) ])
  end

  it "splits the author's own resources from the reflections, and leaves out what moderation hid" do
    community = lakeside
    author = member_in(community)
    memory = shared_memory(author, community)
    seen = memory.add_reflection(by: member_in(community), body: "Seen.")
    memory.add_reflection(by: member_in(community), body: "Hidden.").hide!

    reading = described_class.new(memory, viewer: member_in(community))

    expect(reading.author_parts.map(&:body)).to eq([ "The author's words." ])
    expect(reading.reflections.map(&:resource)).to eq([ seen ])
    expect(reading.reflections.map { |reflection| reflection.resource.credit.name }).to eq([ seen.contributor.full_name ])
  end

  it "shows a writer's photos with their reflection, as the viewer may see them", :photos do
    community = lakeside
    author = member_in(community)
    memory = shared_memory(author, community)
    writer = member_in(community)
    memory.add_reflection(by: writer, body: "I was there.")
    kept = photo_on(memory, by: writer)
    photo_on(memory, by: writer, alt_text: "Hidden one").hide!
    viewer = member_in(community)
    photo_on(memory, by: member_in(community), alt_text: "No words with it")

    reading = described_class.new(memory, viewer: viewer)

    expect(reading.reflections.sole.photos).to eq([ kept ])
    expect(reading.reflections.sole.photos.map { |photo| photo.image.attached? }).to eq([ true ])
    expect(reading.reflections.sole.resource.credit.name).to eq(writer.full_name)
    expect(reading.author_parts.map(&:body)).to eq([ "The author's words." ])
  end

  it "puts each comment under what it was left on" do
    community = lakeside
    author = member_in(community)
    memory = shared_memory(author, community)
    reflection = memory.add_reflection(by: member_in(community), body: "A reflection.")
    on_memory = Comment.create!(commentable: memory, author: member_in(community), body: "On the memory.")
    on_reflection = Comment.create!(commentable: reflection, author: member_in(community), body: "On the reflection.")

    reading = described_class.new(memory, viewer: author)

    expect(reading.comments).to eq([ on_memory ])
    expect(reading.reflections.first.comments).to eq([ on_reflection ])
    expect((reading.comments + reading.reflections.first.comments).map { |comment| comment.credit.name })
      .to eq([ on_memory.author.full_name, on_reflection.author.full_name ])
    expect(reading.reflections.first.resource.credit.name).to eq(reflection.contributor.full_name)
    # Each knows what it is on as the very records this reading holds, so asking about it costs nothing more.
    expect(reading.comments.first.commentable).to equal(reading.memory)
    expect(reading.reflections.first.comments.first.commentable).to equal(reading.reflections.first.resource)
  end

  it "keeps a reflection's comments apart from the memory's when the two share an id" do
    community = lakeside
    author = member_in(community)
    memory = create(:memory, id: 9001, workspace: community, author: author, visibility: "community")
    reflection = MemoryResource.create!(id: 9001, memory: memory, contributor: member_in(community),
      kind: "written_reflection", body: "Same number, different thing.")
    on_memory = Comment.create!(commentable: memory, author: member_in(community), body: "On the memory.")
    on_reflection = Comment.create!(commentable: reflection, author: member_in(community), body: "On the reflection.")

    reading = described_class.new(memory, viewer: author)

    expect(reading.comments).to eq([ on_memory ])
    expect(reading.reflections.sole.comments).to eq([ on_reflection ])
    expect((reading.comments + reading.reflections.sole.comments).map { |comment| comment.credit.name }).to all(be_present)
    expect(reading.reflections.sole.resource.credit.name).to be_present
    expect(reading.reflections.sole.comments.sole.commentable).to equal(reading.reflections.sole.resource)
    expect(reading.comments.sole.commentable).to equal(reading.memory)
  end

  it "folds for the viewer only what they blocked, by their own block, and never what is credited anonymously" do
    community = lakeside
    viewer = member_in(community)
    blocked = member_in(community)
    blocker = member_in(community)
    memory = shared_memory(blocked, community)
    reflection = memory.add_reflection(by: blocked, body: "Theirs too.")
    comment = Comment.create!(commentable: memory, author: blocked, body: "And this.")
    other = Comment.create!(commentable: memory, author: blocker, body: "Someone who blocked the viewer.")
    Block.create!(workspace: community, blocker: viewer, blocked: blocked)
    Block.create!(workspace: community, blocker: blocker, blocked: viewer)
    reading = described_class.new(memory, viewer: viewer)

    expect([ memory, reflection, comment ].map { |record| reading.folded?(record) }).to all(be(true))
    expect(reading.folded?(other)).to be(false)
    expect(described_class.new(memory, viewer: member_in(community)).folded?(memory)).to be(false)
    memory.update!(anonymous: true)
    expect(described_class.new(memory.reload, viewer: viewer).folded?(memory)).to be(false)
  end

  it "names a mention once approved and not under a block, and a typed name as typed" do
    community = lakeside
    author = member_in(community)
    named = member_in(community)
    waiting = member_in(community)
    blocked = member_in(community)
    memory = shared_memory(author, community)
    resource = memory.resources.first
    resource.mention(by: author, person: named).approve!
    resource.mention(by: author, person: waiting)
    resource.mention(by: author, person: blocked).approve!
    resource.mention(by: author, name: "Mr. Hale")
    Block.create!(workspace: community, blocker: blocked, blocked: author)

    names = described_class.new(memory, viewer: member_in(community)).named_on(resource)

    expect(names.map(&:name)).to contain_exactly(named.full_name, "Mr. Hale")
  end

  it "credits a named person as the community does: one who left and removed their name is a former member" do
    community = lakeside
    author = member_in(community)
    stayed = member_in(community)
    left = member_in(community)
    memory = shared_memory(author, community)
    resource = memory.resources.first
    resource.mention(by: author, person: stayed).approve!
    resource.mention(by: author, person: left).approve!
    community.memberships.find_by!(user: left).leave!(remove_name: true)

    names = described_class.new(memory, viewer: author).named_on(resource)

    expect(names).to contain_exactly(Memory::Credit.new(name: stayed.full_name, former_member: false, membership_id: membership_of(stayed, community).id),
      Memory::Credit.new(name: nil, former_member: true))
  end
end
