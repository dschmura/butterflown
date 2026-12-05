require "rails_helper"

RSpec.describe "Admin moderation tools", type: :policy do
  after { Current.workspace = nil }

  describe MembershipPolicy do
    it "lets an admin open a member's moderation history, but never their own" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      member = create(:membership, workspace: community).user
      author = create(:membership, workspace: community).user

      target = community.memberships.find_by!(user: member)
      own = community.memberships.find_by!(user: admin)

      expect(MembershipPolicy.new(admin, target).moderation_history?).to be(true)
      expect(MembershipPolicy.new(admin, own).moderation_history?).to be(false)
      expect(MembershipPolicy.new(member, community.memberships.find_by!(user: author)).moderation_history?).to be(false)
    end

    it "lets an admin clear the memories of someone removed for cause, and only then" do
      community = create(:workspace, max_members: 20, anonymous_posting: true).tap { |w| Current.workspace = w }
      admin = create(:membership, :admin, workspace: community).user
      member = create(:membership, workspace: community).user
      author = create(:membership, workspace: community).user

      target = community.memberships.find_by!(user: member)
      expect(MembershipPolicy.new(admin, target).clear_memories_for_cause?).to be(false)

      target.remove_for_cause!(by: admin, reason: "Threats")

      expect(MembershipPolicy.new(admin, target).clear_memories_for_cause?).to be(true)
      expect(MembershipPolicy.new(author, target).clear_memories_for_cause?).to be(false)
    end
  end
end
