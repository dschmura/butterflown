require "rails_helper"

RSpec.describe Moderation do
  def admin_named(first_name, community:)
    create(:membership, :admin, workspace: community, user: create(:user, first_name: first_name)).user
  end

  def handlers(*involving, community:)
    described_class.admins_for(community, involving: involving)
  end

  it "hands an item to every admin, owner included" do
    community = create(:workspace, max_members: 20)
    member = create(:membership, workspace: community).user
    other_member = create(:membership, workspace: community).user

    rowan = admin_named("Rowan", community:)
    owner = create(:membership, :owner, workspace: community).user

    expect(handlers(member, other_member, community:)).to contain_exactly(rowan, owner)
  end

  it "routes around an admin with a block either way with anyone involved" do
    community = create(:workspace, max_members: 20)
    member = create(:membership, workspace: community).user
    other_member = create(:membership, workspace: community).user

    rowan = admin_named("Rowan", community:)
    sage = admin_named("Sage", community:)
    teal = admin_named("Teal", community:)
    Block.create!(workspace: community, blocker: member, blocked: rowan)
    Block.create!(workspace: community, blocker: sage, blocked: other_member)

    expect(handlers(member, other_member, community:)).to contain_exactly(teal)
  end

  it "counts a block made in every community they share" do
    community = create(:workspace, max_members: 20)
    member = create(:membership, workspace: community).user

    rowan = admin_named("Rowan", community:)
    sage = admin_named("Sage", community:)
    elsewhere = create(:workspace)
    [ member, rowan ].each { |user| create(:membership, workspace: elsewhere, user: user) }
    Block.create!(workspace: elsewhere, blocker: member, blocked: rowan, everywhere: true)

    expect(handlers(member, community:)).to contain_exactly(sage)
  end

  it "ignores a block made in another community only" do
    community = create(:workspace, max_members: 20)
    member = create(:membership, workspace: community).user

    rowan = admin_named("Rowan", community:)
    elsewhere = create(:workspace)
    [ member, rowan ].each { |user| create(:membership, workspace: elsewhere, user: user) }
    Block.create!(workspace: elsewhere, blocker: member, blocked: rowan)

    expect(handlers(member, community:)).to contain_exactly(rowan)
  end

  it "falls back to the blocked admins when no other admin is clear" do
    community = create(:workspace, max_members: 20)
    member = create(:membership, workspace: community).user

    rowan = admin_named("Rowan", community:)
    Block.create!(workspace: community, blocker: member, blocked: rowan)

    expect(handlers(member, community:)).to contain_exactly(rowan)
  end

  it "never hands an admin an item they are part of" do
    community = create(:workspace, max_members: 20)
    member = create(:membership, workspace: community).user

    rowan = admin_named("Rowan", community:)
    sage = admin_named("Sage", community:)

    expect(handlers(member, rowan, community:)).to contain_exactly(sage)
  end

  it "has no admin when the only admin is part of it" do
    community = create(:workspace, max_members: 20)
    member = create(:membership, workspace: community).user

    rowan = admin_named("Rowan", community:)

    expect(handlers(member, rowan, community:)).to be_empty
  end

  describe ".handlers" do
    it "is the admins whenever one isn't part of it" do
      community = create(:workspace, max_members: 20)
      member = create(:membership, workspace: community).user
      operator = create(:user).tap { |user| Operatorship.grant!(user: user) }

      rowan = admin_named("Rowan", community:)
      operator

      expect(described_class.handlers(community, involving: [ member ])).to contain_exactly(rowan)
    end

    it "goes to the operators when every admin is part of it" do
      community = create(:workspace, max_members: 20)
      member = create(:membership, workspace: community).user
      operator = create(:user).tap { |user| Operatorship.grant!(user: user) }

      rowan = admin_named("Rowan", community:)
      operator
      former = create(:user).tap { |user| Operatorship.grant!(user: user).revoke! }

      expect(described_class.handlers(community, involving: [ member, rowan ])).to contain_exactly(operator)
      expect(described_class.handlers(community, involving: [ member, rowan ])).not_to include(former)
    end

    it "never hands an item to an operator who is part of it, and has nobody when every operator is" do
      community = create(:workspace, max_members: 20)
      operator = create(:user).tap { |user| Operatorship.grant!(user: user) }

      rowan = admin_named("Rowan", community:)
      other = create(:user).tap { |user| Operatorship.grant!(user: user) }

      expect(described_class.handlers(community, involving: [ operator, rowan ])).to contain_exactly(other)
      expect(described_class.handlers(community, involving: [ operator, other, rowan ])).to be_empty
    end

    it "stays with blocked admins rather than going to the operators" do
      community = create(:workspace, max_members: 20)
      member = create(:membership, workspace: community).user
      operator = create(:user).tap { |user| Operatorship.grant!(user: user) }

      rowan = admin_named("Rowan", community:)
      operator
      Block.create!(workspace: community, blocker: member, blocked: rowan)

      expect(described_class.handlers(community, involving: [ member ])).to contain_exactly(rowan)
    end
  end

  it "leaves out admins who have left" do
    community = create(:workspace, max_members: 20)
    member = create(:membership, workspace: community).user

    rowan = admin_named("Rowan", community:)
    community.memberships.find_by(user: rowan).leave!

    expect(handlers(member, community:)).to be_empty
  end
end
