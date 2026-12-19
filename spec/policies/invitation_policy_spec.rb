require "rails_helper"

RSpec.describe InvitationPolicy do
  def policy_for_member(*traits)
    workspace = create(:workspace)
    Current.workspace = workspace
    user = create(:user)
    create(:membership, *traits, user: user, workspace: workspace)
    described_class.new(user, create(:invitation, invitable: workspace))
  end

  def resend_policy(actor_trait, invitation_role:)
    workspace = create(:workspace)
    Current.workspace = workspace
    user = create(:user)
    create(:membership, actor_trait, user: user, workspace: workspace)
    described_class.new(user, create(:invitation, invitable: workspace, role: Role.system_default!(invitation_role)))
  end

  describe "for owner" do
    it "allows index" do
      policy = policy_for_member(:owner)

      expect(policy.index?).to be true
    end

    it "allows create" do
      policy = policy_for_member(:owner)

      expect(policy.create?).to be true
    end

    it "allows destroy" do
      policy = policy_for_member(:owner)

      expect(policy.destroy?).to be true
    end

    it "allows resend" do
      policy = policy_for_member(:owner)

      expect(policy.resend?).to be true
    end
  end

  describe "for member" do
    it "allows index" do
      policy = policy_for_member

      expect(policy.index?).to be true
    end

    it "denies create" do
      policy = policy_for_member

      expect(policy.create?).to be false
    end

    it "denies destroy" do
      policy = policy_for_member

      expect(policy.destroy?).to be false
    end
  end

  describe "for viewer" do
    it "allows index" do
      policy = policy_for_member(:viewer)

      expect(policy.index?).to be true
    end

    it "denies create" do
      policy = policy_for_member(:viewer)

      expect(policy.create?).to be false
    end

    it "denies destroy" do
      policy = policy_for_member(:viewer)

      expect(policy.destroy?).to be false
    end

    it "denies resend" do
      policy = policy_for_member(:viewer)

      expect(policy.resend?).to be false
    end
  end

  describe "resending and revoking follow the invitation's role" do
    it "denies an admin resending an Owner invitation" do
      expect(resend_policy(:admin, invitation_role: "owner").resend?).to be(false)
    end

    it "permits an admin to resend a Member invitation" do
      expect(resend_policy(:admin, invitation_role: "member").resend?).to be(true)
    end

    it "permits an owner to resend an Owner invitation" do
      expect(resend_policy(:owner, invitation_role: "owner").resend?).to be(true)
    end

    it "denies an admin revoking an Owner invitation" do
      expect(resend_policy(:admin, invitation_role: "owner").destroy?).to be(false)
    end

    it "permits an admin to revoke a Member invitation" do
      expect(resend_policy(:admin, invitation_role: "member").destroy?).to be(true)
    end

    it "permits an owner to revoke an Owner invitation" do
      expect(resend_policy(:owner, invitation_role: "owner").destroy?).to be(true)
    end

    it "answers for an invitation with no role as it does for revoking it" do
      invitation = create(:invitation, :client)
      Current.workspace = invitation.invitable.workspace
      user = create(:user)
      create(:membership, :admin, user: user, workspace: Current.workspace)
      policy = described_class.new(user, invitation)

      expect(policy.resend?).to eq(policy.destroy?)
    end
  end
end
