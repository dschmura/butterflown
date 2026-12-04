require "rails_helper"

# A person page's memories: what they shared under their name and what they are named in, inside what the viewer
# can see, and nothing across a block. /docs/developer/people
RSpec.describe Memory, ".featuring", type: :model, community_members: true, taking_part: true do
  def named_in(community, author, person)
    community_memory(community, author).tap do |memory|
      memory.resources.first.mention(by: author, person: person).tap(&:save!)
    end
  end

  it "finds the memories they shared and the ones that name them, newest first" do
    community = lakeside
    cleo = member_in(community, mention_setting: "okay")
    author = member_in(community)
    viewer = member_in(community)
    shared = travel_to(2.days.ago) { community_memory(community, cleo) }
    named = travel_to(1.day.ago) { named_in(community, author, cleo) }
    community_memory(community, author)

    expect(Memory.featuring(cleo, viewer: viewer).order(created_at: :desc, id: :desc)).to eq([ named, shared ])
  end

  it "never finds one they shared anonymously, or one the viewer can't see" do
    community = lakeside
    cleo = member_in(community)
    viewer = member_in(community)
    community_memory(community, cleo, anonymous: true)
    community_memory(community, cleo, visibility: "only_me")

    expect(Memory.featuring(cleo, viewer: viewer)).to be_empty
  end

  it "doesn't find a mention still waiting for their answer" do
    community = lakeside
    cleo = member_in(community, mention_setting: "approve")
    author = member_in(community)
    viewer = member_in(community)
    named_in(community, author, cleo)

    expect(Memory.featuring(cleo, viewer: viewer)).to be_empty
  end

  it "finds nothing across a block, whichever of them blocked the other" do
    community = lakeside
    cleo = member_in(community, mention_setting: "okay")
    blocker = member_in(community)
    blocked = member_in(community)
    author = member_in(community)
    community_memory(community, cleo)
    named_in(community, author, cleo)
    Block.create!(workspace: community, blocker: blocker, blocked: cleo)
    Block.create!(workspace: community, blocker: cleo, blocked: blocked)

    expect([ Memory.featuring(cleo, viewer: blocker), Memory.featuring(cleo, viewer: blocked) ]).to all(be_empty)
  end

  it "leaves out a memory naming them by someone the viewer blocked, as the viewer's feed does" do
    community = lakeside
    cleo = member_in(community, mention_setting: "okay")
    blocked = member_in(community)
    viewer = member_in(community)
    named_in(community, blocked, cleo)
    Block.create!(workspace: community, blocker: viewer, blocked: blocked)

    expect(Memory.featuring(cleo, viewer: viewer)).to be_empty
  end

  it "finds their own memories for themselves, the ones only they can see too" do
    community = lakeside
    cleo = member_in(community)
    draft = community_memory(community, cleo, visibility: "only_me")

    expect(Memory.featuring(cleo, viewer: cleo)).to eq([ draft ])
  end
end
