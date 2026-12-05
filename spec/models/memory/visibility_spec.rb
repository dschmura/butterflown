require "rails_helper"

# Every viewer is checked against the exact set of memories they may see, in one world with decoys,
# so a query that returns nothing or everything fails most rows. See /docs/developer/memory-visibility.
RSpec.describe Memory, ".visible_to", type: :model do
  def join(workspace, *traits, **attrs)
    create(:membership, *traits, workspace: workspace, **attrs).user
  end

  def remember(author, community, visibility: "community", **attrs)
    create(:memory, workspace: community, author: author, visibility: visibility, **attrs)
  end

  def name(memory, *people)
    people.each { |person| MemoryAccess.create!(memory: memory, user: person) }
    memory
  end

  def mention(memory, person, by:)
    memory.resources.first.mention(person: person, by: by).tap { |t| raise t.errors.full_messages.to_sentence unless t.persisted? }
  end

  # One community with a viewer of every kind, a memory of every visibility, and a decoy in another community.
  def world
    community = create(:workspace, max_members: 50)
    elsewhere = create(:workspace)
    people = {
      author: join(community), member: join(community), admin: join(community, :admin), owner: join(community, :owner),
      guest: join(community, :viewer), named_member: join(community), named_guest: join(community, :viewer),
      named_admin: join(community, :admin), leaver: join(community), blocked: join(community),
      mentioned: join(community), mentioned_guest: join(community, :viewer), stranger: join(elsewhere)
    }
    author = people[:author]
    memories = {
      only_me: remember(author, community, visibility: "only_me"),
      specific: name(remember(author, community, visibility: "specific_people"),
        *people.values_at(:named_member, :named_guest, :named_admin, :leaver, :blocked)),
      shared: name(remember(author, community), people[:named_guest]),
      open_to_guests: remember(author, community, visible_to_guests: true),
      withdrawn: name(remember(author, community, visibility: "only_me"), people[:named_member]),
      deleted: remember(author, community).tap { |memory| memory.update_columns(discarded_at: Time.current) },
      left_behind: remember(people[:leaver], community),
      decoy: remember(people[:stranger], elsewhere, visible_to_guests: true)
    }
    mention(memories[:specific], people[:mentioned], by: author)
    mention(memories[:withdrawn], people[:mentioned], by: author)
    mention(memories[:shared], people[:mentioned_guest], by: author)
    Block.create!(workspace: community, blocker: author, blocked: people[:blocked])
    community.memberships.find_by!(user: people[:leaver]).update_columns(discarded_at: Time.current)
    { community:, **people, **memories }
  end

  def seen_by(viewer)
    Memory.visible_to(viewer)
  end

  expected = {
    author: %i[only_me specific shared open_to_guests withdrawn left_behind],
    member: %i[shared open_to_guests left_behind],
    admin: %i[shared open_to_guests left_behind],
    owner: %i[shared open_to_guests left_behind],
    guest: %i[open_to_guests],
    named_member: %i[specific shared open_to_guests left_behind],
    named_guest: %i[specific shared open_to_guests],
    named_admin: %i[specific shared open_to_guests left_behind],
    leaver: %i[],
    blocked: %i[left_behind],
    mentioned: %i[specific shared open_to_guests left_behind],
    mentioned_guest: %i[shared open_to_guests],
    stranger: %i[decoy]
  }

  expected.each do |viewer, memories|
    it "shows the #{viewer.to_s.tr('_', ' ')} exactly what they may see" do
      everyone = world

      expect(seen_by(everyone[viewer])).to match_array(everyone.values_at(*memories))
    end
  end

  it "keeps a private memory from admins and the owner, who see the shared ones beside it" do
    world => { admin:, owner:, shared:, only_me:, specific: }

    [ admin, owner ].each do |viewer|
      expect(seen_by(viewer)).to include(shared)
      expect(seen_by(viewer)).not_to include(only_me, specific)
    end
  end

  it "shows nothing to someone not signed in" do
    world

    expect(Memory.visible_to(nil)).to be_empty
  end

  it "keeps an archived community readable" do
    world => { community:, member:, shared:, open_to_guests:, left_behind: }
    community.update_columns(archived_at: Time.current)

    expect(seen_by(member)).to match_array([ shared, open_to_guests, left_behind ])
  end

  it "shows nothing from a deleted community, even to the author" do
    world => { community:, author:, stranger:, decoy: }
    community.update_columns(discarded_at: Time.current)

    expect(seen_by(author)).to be_empty
    expect(seen_by(stranger)).to eq([ decoy ])
  end

  it "shows nothing from a suspended community, even to the author" do
    world => { community:, author:, stranger:, decoy: }
    community.update_columns(suspended_at: Time.current)

    expect(seen_by(author)).to be_empty
    expect(seen_by(stranger)).to eq([ decoy ])
  end

  it "chains from a community's memories without leaking another community's" do
    world => { community:, stranger:, shared:, open_to_guests:, left_behind: }
    stranger_here = join(community)

    expect(community.memories.visible_to(stranger)).to be_empty
    expect(community.memories.visible_to(stranger_here)).to match_array([ shared, open_to_guests, left_behind ])
  end
end

RSpec.describe Memory, "hidden for me", type: :model, community_members: true do
  # An author's memory in a community, a viewer who will hide it, and an onlooker who won't.
  def shared_memory
    community = create(:workspace, max_members: 20)
    author = member_in(community)
    viewer = member_in(community)
    onlooker = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    { community:, author:, viewer:, onlooker:, memory:, resource: memory.resources.first }
  end

  def reflection_on(memory, by:) = create(:memory_resource, memory: memory, contributor: by)

  def comment_on(commentable, by:, body:) = Comment.create!(commentable: commentable, author: by, body: body)

  it "takes the memory out of their sight at once, and nobody else's" do
    shared_memory => { viewer:, onlooker:, memory: }

    memory.hide_for!(viewer)

    expect(Memory.visible_to(viewer)).to be_empty
    expect(Memory.visible_to(onlooker)).to eq([ memory ])
  end

  it "takes its resources and reflections out of their sight, and nobody else's" do
    shared_memory => { viewer:, onlooker:, memory:, resource: }
    reflection = reflection_on(memory, by: onlooker)

    memory.hide_for!(viewer)

    expect(MemoryResource.visible_to(viewer)).to be_empty
    expect(MemoryResource.visible_to(onlooker)).to contain_exactly(resource, reflection)
  end

  it "takes its comments out of their sight, and nobody else's" do
    shared_memory => { author:, viewer:, onlooker:, memory: }
    comment = comment_on(memory, by: onlooker, body: "I was there too")
    reply = comment_on(reflection_on(memory, by: onlooker), by: author, body: "So you were")

    memory.hide_for!(viewer)

    expect(Comment.visible_to(viewer)).to be_empty
    expect(Comment.visible_to(onlooker)).to contain_exactly(comment, reply)
  end

  it "keeps hiding what is added to it later, which everyone else sees" do
    shared_memory => { author:, viewer:, onlooker:, memory:, resource: }

    memory.hide_for!(viewer)
    later = create(:memory_resource, memory: memory, contributor: author)
    reflection = reflection_on(memory, by: onlooker)
    comment = comment_on(memory, by: onlooker, body: "I was there too")
    reply = comment_on(reflection, by: author, body: "So you were")

    expect([ MemoryResource.visible_to(viewer), Comment.visible_to(viewer) ]).to all(be_empty)
    expect(MemoryResource.visible_to(onlooker)).to contain_exactly(resource, later, reflection)
    expect(Comment.visible_to(onlooker)).to contain_exactly(comment, reply)
  end

  it "leaves it out of their browsing and tags" do
    shared_memory => { community:, author:, viewer:, onlooker:, memory: }
    tag = Tag.for("Graduation", community: community)
    Tagging.create!(taggable: memory, tag: tag, added_by: author)

    memory.hide_for!(viewer)

    expect([ Memory.browse_for(viewer, tags: [ tag ]), Tagging.visible_to(viewer) ]).to all(be_empty)
    expect(Memory.browse_for(onlooker, tags: [ tag ])).to eq([ memory ])
    expect(Tagging.visible_to(onlooker).size).to eq(1)
  end

  it "leaves its mentions out of their sight, and nobody else's" do
    shared_memory => { author:, viewer:, onlooker:, memory:, resource: }
    mention = resource.mention(by: author, person: onlooker)

    memory.hide_for!(viewer)

    expect(Mention.visible_to(viewer)).to be_empty
    expect(Mention.visible_to(onlooker)).to eq([ mention ])
  end

  it "is listed for them alone, to take off whenever they like" do
    shared_memory => { viewer:, onlooker:, memory: }
    memory.hide_for!(viewer)

    expect([ Memory.hidden_for(viewer), Memory.hidden_for(onlooker) ]).to eq([ [ memory ], [] ])

    memory.show_again_to!(viewer)

    expect(Memory.visible_to(viewer)).to eq([ memory ])
    expect(Memory.hidden_for(viewer)).to be_empty
  end

  it "takes off only itself: a resource hidden on its own before stays hidden" do
    shared_memory => { viewer:, memory:, resource: }
    resource.hide_for!(viewer)
    memory.hide_for!(viewer)

    memory.show_again_to!(viewer)

    expect(MemoryResource.visible_to(viewer)).to be_empty
    expect(Memory.visible_to(viewer)).to eq([ memory ])
  end

  it "still counts it when counting_hidden_for_me, so they can hide one resource or ask for its removal" do
    shared_memory => { viewer:, memory:, resource: }

    memory.hide_for!(viewer)

    expect(Memory.visible_to(viewer, counting_hidden_for_me: true)).to eq([ memory ])
    expect(MemoryResource.visible_to(viewer, counting_hidden_for_me: true)).to eq([ resource ])
    expect { resource.hide_for!(viewer) }.to change(PersonalHide, :count).by(1)
  end
end
