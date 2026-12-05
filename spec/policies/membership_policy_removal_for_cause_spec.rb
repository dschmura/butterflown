require "rails_helper"

RSpec.describe MembershipPolicy, "#remove_for_cause?", community_members: true do
  after { Current.workspace = nil }

  def permitted?(actor, target)
    described_class.new(actor, target).remove_for_cause?
  end

  it "lets an admin or the owner remove a member for cause" do
    community = create(:workspace, max_members: 10).tap { |w| Current.workspace = w }

    [ member_in(community, :admin), member_in(community, :owner) ].each do |actor|
      expect(permitted?(actor, create(:membership, workspace: community))).to be true
    end
  end

  it "refuses an admin removing the owner, a role they couldn't grant" do
    community = create(:workspace, max_members: 10).tap { |w| Current.workspace = w }

    owner = member_in(community, :owner)

    expect(permitted?(member_in(community, :admin), community.memberships.find_by(user: owner))).to be false
  end

  it "refuses a member" do
    community = create(:workspace, max_members: 10).tap { |w| Current.workspace = w }

    expect(permitted?(member_in(community), create(:membership, workspace: community))).to be false
  end

  it "refuses removing yourself for cause; you leave instead" do
    community = create(:workspace, max_members: 10).tap { |w| Current.workspace = w }

    admin = member_in(community, :admin)

    expect(permitted?(admin, community.memberships.find_by(user: admin))).to be false
  end

  it "lets an admin apply it to someone who left or was removed, so going first can't dodge it" do
    community = create(:workspace, max_members: 10).tap { |w| Current.workspace = w }

    admin = member_in(community, :admin)
    left = create(:membership, workspace: community).tap(&:leave!)
    removed = create(:membership, workspace: community).tap { |membership| membership.deactivate!(removed_by: admin) }

    expect([ left, removed ].map { |membership| permitted?(admin, membership) }).to all(be true)
  end

  it "refuses someone already removed for cause" do
    community = create(:workspace, max_members: 10).tap { |w| Current.workspace = w }

    admin = member_in(community, :admin)
    gone = create(:membership, workspace: community).tap { |membership| membership.remove_for_cause!(by: admin, reason: "Threats") }

    expect(permitted?(admin, gone)).to be false
  end

  it "refuses an admin from another community" do
    community = create(:workspace, max_members: 10).tap { |w| Current.workspace = w }

    target = create(:membership, workspace: community)
    outsider = create(:membership, :admin, workspace: create(:workspace)).user

    expect(permitted?(outsider, target)).to be false
  end
end
