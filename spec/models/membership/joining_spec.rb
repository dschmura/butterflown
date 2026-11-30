require "rails_helper"

RSpec.describe Membership::Joining, community_members: true do
  let(:community) { lakeside }
  let(:inviter) { member_in(community, :admin) }
  let(:newcomer) { create(:user, first_name: "Rosa", last_name: "Lind") }

  def admitted(user = newcomer)
    community.admit(user, role: Role.system_default!("member"), granted_by: inviter)
  end

  describe "admission" do
    it "starts a new member at the welcome" do
      membership = admitted

      expect(membership.joining_step).to eq("welcome")
      expect(membership).to be_joining
    end

    it "starts someone coming back at the welcome too, so they agree to the code again" do
      membership = create(:membership, :deactivated, user: newcomer, workspace: community)

      expect(admitted).to eq(membership)
      expect(membership.reload.joining_step).to eq("welcome")
    end

    it "leaves an existing member's place alone when a project invitation adopts them" do
      membership = create(:membership, user: newcomer, workspace: community)

      community.admit(newcomer, role: Role.system_default!("member"), granted_by: inviter, on_existing: :adopt)

      expect(membership.reload.joining_step).to be_nil
    end

    it "never puts the founder of a community through it" do
      owner = create(:user)
      created = Workspace.create_owned({ name: "Pine Hall" }, owner: owner)

      expect(created.memberships.find_by!(user: owner).joining_step).to be_nil
    end
  end

  describe "the steps, in order" do
    let(:membership) { admitted }

    it "goes welcome, guidelines, mentions, profile, then done" do
      membership.welcomed!
      expect(membership.joining_step).to eq("guidelines")

      membership.accept_guidelines!
      expect(membership.joining_step).to eq("mentions")

      membership.choose_mention_setting!("okay")
      expect(membership.joining_step).to eq("profile")
      expect(membership.mention_setting).to eq("okay")

      expect(membership.finish_profile(first_name: "Rosa", last_name: "Lind", arrived_year: "1994", left_year: "1997",
                                       arrived_year_approximate: "1")).to be(true)
      expect(membership.reload.joining_step).to be_nil
      expect(membership).not_to be_joining
      expect(membership).to have_attributes(arrived_year: 1994, left_year: 1997, arrived_year_approximate: true, left_year_approximate: false)
    end

    it "records agreeing to the code of conduct, for this community and this version" do
      membership.welcomed!

      expect { membership.accept_guidelines! }.to change(CodeOfConductAcceptance, :count).by(1)
      expect(CodeOfConductAcceptance.sole).to have_attributes(user: newcomer, workspace: community, version: CodeOfConduct::VERSION)
    end

    it "refuses a step that isn't the current one, so a replayed form can't skip the code" do
      expect { membership.accept_guidelines! }.to raise_error(Membership::Joining::OutOfStep)
      expect(CodeOfConductAcceptance.count).to eq(0)
      expect(membership.reload.joining_step).to eq("welcome")
    end

    it "refuses a mention setting that isn't one of the two" do
      membership.welcomed!
      membership.accept_guidelines!

      expect { membership.choose_mention_setting!("everyone") }.to raise_error(ArgumentError)
      expect(membership.reload.joining_step).to eq("mentions")
    end
  end

  describe "the profile step" do
    let(:membership) do
      admitted.tap do |m|
        m.welcomed!
        m.accept_guidelines!
        m.choose_mention_setting!("approve")
      end
    end

    def finish(**overrides)
      membership.finish_profile(first_name: "Rosa", last_name: "Lind", arrived_year: "1994", left_year: "1997", **overrides)
    end

    it "needs the year they arrived, but not one they left: blank is still there, or not saying" do
      expect(finish(arrived_year: "", left_year: "")).to be(false)
      expect(membership.errors.attribute_names).to eq([ :arrived_year ])
      expect(membership.reload.joining_step).to eq("profile")

      expect(finish(arrived_year: "1994", left_year: "")).to be(true)
      expect(membership.reload).to have_attributes(arrived_year: 1994, left_year: nil, joining_step: nil)
    end

    it "refuses a leaving year before the arrival" do
      expect(finish(arrived_year: "1997", left_year: "1994")).to be(false)
      expect(membership.errors.attribute_names).to eq([ :left_year ])
    end

    it "takes arriving and leaving in the same year" do
      expect(finish(arrived_year: "1995", left_year: "1995")).to be(true)
    end

    it "refuses a year in the future or one no one could remember" do
      expect(finish(left_year: (Date.current.year + 1).to_s)).to be(false)
      expect(finish(arrived_year: "1899")).to be(false)
    end

    it "needs a name, and keeps the one they give" do
      expect(finish(first_name: "")).to be(false)
      expect(membership.reload.joining_step).to eq("profile")
      expect(newcomer.reload.first_name).to eq("Rosa")

      expect(finish(first_name: "Rosie")).to be(true)
      expect(newcomer.reload.first_name).to eq("Rosie")
    end

    it "doesn't ask for years outside the joining steps" do
      member = create(:membership, workspace: community)

      expect(member).to be_valid
    end
  end
end
