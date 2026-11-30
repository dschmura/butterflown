require "rails_helper"

RSpec.describe PersonalHidePolicy, :community_members do
  let(:community) { create(:workspace, max_members: 30).tap { |w| Current.workspace = w } }
  let(:author) { community_member }
  let(:shared) { create(:memory, workspace: community, author: author, visibility: "community") }

  after { Current.workspace = nil }

  it "lets a member hide what they see for themselves, and take off only their own hide" do
    viewer = community_member
    reflection = shared.add_reflection(by: community_member, body: "Theirs.")

    expect(allowed?(viewer, PersonalHide.new(user: viewer, memory: shared))).to be(true)
    expect(allowed?(viewer, PersonalHide.new(user: viewer, memory_resource: reflection))).to be(true)
    expect(described_class.new(viewer, PersonalHide.new(user: viewer, memory: shared)).destroy?).to be(true)
    expect(described_class.new(viewer, PersonalHide.new(user: community_member, memory: shared)))
      .to have_attributes(create?: false, destroy?: false)
  end

  it "never hides their own memory or their own reflection, or what they can't see" do
    writer = community_member
    mine = shared.add_reflection(by: writer, body: "Mine.")
    private_one = create(:memory, workspace: community, author: author, visibility: "only_me")

    expect(allowed?(author, PersonalHide.new(user: author, memory: shared))).to be(false)
    expect(allowed?(writer, PersonalHide.new(user: writer, memory_resource: mine))).to be(false)
    expect(allowed?(writer, PersonalHide.new(user: writer, memory: private_one))).to be(false)
  end

  it "answers only inside the memory's own community" do
    viewer = community_member
    Current.workspace = create(:membership, workspace: create(:workspace), user: viewer).workspace

    expect(allowed?(viewer, PersonalHide.new(user: viewer, memory: shared))).to be(false)
  end
end
