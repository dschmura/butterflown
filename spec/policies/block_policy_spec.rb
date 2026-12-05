require "rails_helper"

RSpec.describe BlockPolicy, :community_members do
  after { Current.workspace = nil }

  it "lets any community_member, guest or admin block someone" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }

    target = member_in(community)

    [ member_in(community), member_in(community, :viewer), member_in(community, :admin), member_in(community, preset: "reader") ].each do |user|
      expect(described_class.new(user, Block.new(workspace: community, blocker: user, blocked: target)).create?).to be true
    end
  end

  it "refuses someone who isn't a current community_member" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }

    target = member_in(community)

    [ create(:user), member_in(community, :deactivated) ].each do |user|
      expect(described_class.new(user, Block.new(workspace: community, blocker: user, blocked: target)).create?).to be false
    end
  end

  it "refuses blocking on someone else's behalf" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }

    user = member_in(community)

    expect(described_class.new(user, Block.new(workspace: community, blocker: member_in(community), blocked: member_in(community))).create?).to be false
  end

  it "lets only the blocker see or lift the block, never an admin" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }

    blocker = member_in(community)
    block = Block.create!(workspace: community, blocker: blocker, blocked: member_in(community))

    expect(described_class.new(blocker, block)).to have_attributes(show?: true, update?: true, destroy?: true)
    [ member_in(community, :admin), member_in(community, :owner), block.blocked, nil ].each do |user|
      expect(described_class.new(user, block)).to have_attributes(show?: false, update?: false, destroy?: false)
    end
  end

  it "lets the blocker see, widen or lift their block after leaving the community it was made in" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }

    blocker = member_in(community)
    block = Block.create!(workspace: community, blocker: blocker, blocked: member_in(community))
    community.memberships.find_by!(user: blocker).update_columns(discarded_at: Time.current)

    expect(described_class.new(blocker, block)).to have_attributes(show?: true, update?: true, destroy?: true)
  end

  it "lists only the viewer's own blocks, and none without a viewer" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }

    me = member_in(community)
    mine = Block.create!(workspace: community, blocker: me, blocked: member_in(community))
    Block.create!(workspace: community, blocker: member_in(community), blocked: me)

    expect(described_class::Scope.new(me, Block.all).resolve).to contain_exactly(mine)
    expect(described_class::Scope.new(nil, Block.all).resolve).to be_empty
  end
end
