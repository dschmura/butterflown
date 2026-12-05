require "rails_helper"

RSpec.describe PersonalHidePolicy, :community_members do
  after { Current.workspace = nil }

  it "lets a member hide what they see for themselves, and take off only their own hide" do
    community = create(:workspace, max_members: 30).tap { |w| Current.workspace = w }
    author = member_in(community)
    shared = create(:memory, workspace: community, author: author, visibility: "community")

    viewer = member_in(community)
    reflection = shared.add_reflection(by: member_in(community), body: "Theirs.")

    expect(allowed?(viewer, PersonalHide.new(user: viewer, memory: shared))).to be(true)
    expect(allowed?(viewer, PersonalHide.new(user: viewer, memory_resource: reflection))).to be(true)
    expect(described_class.new(viewer, PersonalHide.new(user: viewer, memory: shared)).destroy?).to be(true)
    expect(described_class.new(viewer, PersonalHide.new(user: member_in(community), memory: shared)))
      .to have_attributes(create?: false, destroy?: false)
  end

  it "never hides their own memory or their own reflection, or what they can't see" do
    community = create(:workspace, max_members: 30).tap { |w| Current.workspace = w }
    author = member_in(community)
    shared = create(:memory, workspace: community, author: author, visibility: "community")

    writer = member_in(community)
    mine = shared.add_reflection(by: writer, body: "Mine.")
    private_one = create(:memory, workspace: community, author: author, visibility: "only_me")

    expect(allowed?(author, PersonalHide.new(user: author, memory: shared))).to be(false)
    expect(allowed?(writer, PersonalHide.new(user: writer, memory_resource: mine))).to be(false)
    expect(allowed?(writer, PersonalHide.new(user: writer, memory: private_one))).to be(false)
  end

  it "refuses someone the author blocked, and someone removed for cause; lets someone who blocked the author hide it" do
    community = create(:workspace, max_members: 30).tap { |w| Current.workspace = w }
    author = member_in(community)
    shared = create(:memory, workspace: community, author: author, visibility: "community")

    blocked = member_in(community)
    blocker = member_in(community)
    removed = member_in(community)
    Block.create!(workspace: community, blocker: author, blocked: blocked)
    Block.create!(workspace: community, blocker: blocker, blocked: author)
    community.memberships.find_by!(user: removed).remove_for_cause!(by: member_in(community, :admin), reason: "Harassment.")

    expect(allowed?(blocked, PersonalHide.new(user: blocked, memory: shared))).to be(false)
    expect(allowed?(removed, PersonalHide.new(user: removed, memory: shared))).to be(false)
    expect(allowed?(blocker, PersonalHide.new(user: blocker, memory: shared))).to be(true)
  end

  it "refuses hiding a part moderation already took out of sight" do
    community = create(:workspace, max_members: 30).tap { |w| Current.workspace = w }
    author = member_in(community)
    shared = create(:memory, workspace: community, author: author, visibility: "community")

    viewer = member_in(community)
    reflection = shared.add_reflection(by: member_in(community), body: "Theirs.")
    Flag.hide_directly!(reflection, by: member_in(community, :admin), reason: "harassment")

    expect(allowed?(viewer, PersonalHide.new(user: viewer, memory_resource: reflection))).to be(false)
  end

  it "answers only inside the memory's own community" do
    community = create(:workspace, max_members: 30).tap { |w| Current.workspace = w }
    author = member_in(community)
    shared = create(:memory, workspace: community, author: author, visibility: "community")

    viewer = member_in(community)
    Current.workspace = create(:membership, workspace: create(:workspace), user: viewer).workspace

    expect(allowed?(viewer, PersonalHide.new(user: viewer, memory: shared))).to be(false)
  end
end
