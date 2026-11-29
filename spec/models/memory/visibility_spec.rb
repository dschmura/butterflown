require "rails_helper"

# Every viewer is checked against the exact set of memories they may see, in one world with decoys,
# so a query that returns nothing or everything fails most rows. See /docs/developer/memory-visibility.
RSpec.describe Memory, ".visible_to", type: :model do
  let(:community) { create(:workspace, max_members: 50) }
  let(:elsewhere) { create(:workspace) }

  def join(workspace, *traits, **attrs)
    create(:membership, *traits, workspace: workspace, **attrs).user
  end

  def remember(author, visibility: "community", workspace: community, **attrs)
    create(:memory, workspace: workspace, author: author, visibility: visibility, **attrs)
  end

  def name(memory, *people)
    people.each { |person| MemoryAccess.create!(memory: memory, user: person) }
    memory
  end

  let!(:author) { join(community) }
  let!(:member) { join(community) }
  let!(:admin) { join(community, :admin) }
  let!(:owner) { join(community, :owner) }
  let!(:guest) { join(community, :viewer) }
  let!(:named_member) { join(community) }
  let!(:named_guest) { join(community, :viewer) }
  let!(:named_admin) { join(community, :admin) }
  let!(:leaver) { join(community) }
  let!(:blocked) { join(community) }
  let!(:mentioned) { join(community) }
  let!(:mentioned_guest) { join(community, :viewer) }
  let!(:stranger) { join(elsewhere) }

  let!(:only_me) { remember(author, visibility: "only_me") }
  let!(:specific) { name(remember(author, visibility: "specific_people"), named_member, named_guest, named_admin, leaver, blocked) }
  let!(:shared) { name(remember(author), named_guest) }
  let!(:open_to_guests) { remember(author, visible_to_guests: true) }
  let!(:withdrawn) { name(remember(author, visibility: "only_me"), named_member) }
  let!(:deleted) { remember(author).tap { |memory| memory.update_columns(discarded_at: Time.current) } }
  let!(:left_behind) { remember(leaver) }
  let!(:decoy) { remember(stranger, workspace: elsewhere, visible_to_guests: true) }

  def mention(memory, person)
    memory.resources.first.mention(person: person, by: author).tap { |t| raise t.errors.full_messages.to_sentence unless t.persisted? }
  end

  before do
    mention(specific, mentioned)
    mention(withdrawn, mentioned)
    mention(shared, mentioned_guest)
    Block.create!(workspace: community, blocker: author, blocked: blocked)
    community.memberships.find_by!(user: leaver).update_columns(discarded_at: Time.current)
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
      expect(seen_by(public_send(viewer))).to match_array(memories.map { |memory| public_send(memory) })
    end
  end

  it "keeps a private memory from admins and the owner, who see the shared ones beside it" do
    [ admin, owner ].each do |viewer|
      expect(seen_by(viewer)).to include(shared)
      expect(seen_by(viewer)).not_to include(only_me, specific)
    end
  end

  it "shows nothing to someone not signed in" do
    expect(Memory.visible_to(nil)).to be_empty
  end

  it "keeps an archived community readable" do
    community.update_columns(archived_at: Time.current)

    expect(seen_by(member)).to match_array([ shared, open_to_guests, left_behind ])
  end

  it "shows nothing from a deleted community, even to the author" do
    community.update_columns(discarded_at: Time.current)

    expect(seen_by(author)).to be_empty
    expect(seen_by(stranger)).to eq([ decoy ])
  end

  it "shows nothing from a suspended community, even to the author" do
    community.update_columns(suspended_at: Time.current)

    expect(seen_by(author)).to be_empty
    expect(seen_by(stranger)).to eq([ decoy ])
  end

  it "chains from a community's memories without leaking another community's" do
    stranger_here = join(community)

    expect(community.memories.visible_to(stranger)).to be_empty
    expect(community.memories.visible_to(stranger_here)).to match_array([ shared, open_to_guests, left_behind ])
  end
end

RSpec.describe Memory, "hidden for me", type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 20) }
  let(:author) { community_member }
  let(:viewer) { community_member }
  let(:onlooker) { community_member }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }
  let(:resource) { memory.resources.first }
  let(:reflection) { create(:memory_resource, memory: memory, contributor: onlooker) }
  let(:comment) { Comment.create!(commentable: memory, author: onlooker, body: "I was there too") }
  let(:reply) { Comment.create!(commentable: reflection, author: author, body: "So you were") }

  it "takes the memory out of their sight at once, and nobody else's" do
    memory.hide_for!(viewer)

    expect(Memory.visible_to(viewer)).to be_empty
    expect(Memory.visible_to(onlooker)).to eq([ memory ])
  end

  it "takes its resources and reflections out of their sight, and nobody else's" do
    reflection
    memory.hide_for!(viewer)

    expect(MemoryResource.visible_to(viewer)).to be_empty
    expect(MemoryResource.visible_to(onlooker)).to contain_exactly(resource, reflection)
  end

  it "takes its comments out of their sight, and nobody else's" do
    [ comment, reply ]
    memory.hide_for!(viewer)

    expect(Comment.visible_to(viewer)).to be_empty
    expect(Comment.visible_to(onlooker)).to contain_exactly(comment, reply)
  end

  it "keeps hiding what is added to it later, which everyone else sees" do
    memory.hide_for!(viewer)
    later = create(:memory_resource, memory: memory, contributor: author)
    [ reflection, comment, reply ]

    expect([ MemoryResource.visible_to(viewer), Comment.visible_to(viewer) ]).to all(be_empty)
    expect(MemoryResource.visible_to(onlooker)).to contain_exactly(resource, later, reflection)
    expect(Comment.visible_to(onlooker)).to contain_exactly(comment, reply)
  end

  it "leaves it out of their browsing and tags" do
    tag = Tag.for("Graduation", community: community)
    Tagging.create!(taggable: memory, tag: tag, added_by: author)
    memory.hide_for!(viewer)

    expect([ Memory.browse_for(viewer, tags: [ tag ]), Tagging.visible_to(viewer) ]).to all(be_empty)
    expect(Memory.browse_for(onlooker, tags: [ tag ])).to eq([ memory ])
    expect(Tagging.visible_to(onlooker).size).to eq(1)
  end

  it "leaves its mentions out of their sight, and nobody else's" do
    mention = resource.mention(by: author, person: onlooker)
    memory.hide_for!(viewer)

    expect(Mention.visible_to(viewer)).to be_empty
    expect(Mention.visible_to(onlooker)).to eq([ mention ])
  end

  it "is listed for them alone, to take off whenever they like" do
    memory.hide_for!(viewer)

    expect([ Memory.hidden_for(viewer), Memory.hidden_for(onlooker) ]).to eq([ [ memory ], [] ])

    memory.show_again_to!(viewer)

    expect(Memory.visible_to(viewer)).to eq([ memory ])
    expect(Memory.hidden_for(viewer)).to be_empty
  end

  it "takes off only itself: a resource hidden on its own before stays hidden" do
    resource.hide_for!(viewer)
    memory.hide_for!(viewer)

    memory.show_again_to!(viewer)

    expect(MemoryResource.visible_to(viewer)).to be_empty
    expect(Memory.visible_to(viewer)).to eq([ memory ])
  end

  it "still counts it when counting_hidden_for_me, so they can hide one resource or ask for its removal" do
    memory.hide_for!(viewer)

    expect(Memory.visible_to(viewer, counting_hidden_for_me: true)).to eq([ memory ])
    expect(MemoryResource.visible_to(viewer, counting_hidden_for_me: true)).to eq([ resource ])
    expect { resource.hide_for!(viewer) }.to change(PersonalHide, :count).by(1)
  end
end
