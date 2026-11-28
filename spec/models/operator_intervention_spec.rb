require "rails_helper"

RSpec.describe OperatorIntervention, type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 20) }
  let(:operator) { create(:user).tap { |user| Operatorship.grant!(user: user) } }
  let(:abusing) { community.memberships.find_by!(user: community_member(:admin)) }
  let(:trusted) { community.memberships.find_by!(user: community_member) }

  def intervene(appoint: trusted, as: "admin", remove: abusing, removal: "removed", by: operator, reason: "Took over the community to harass a member")
    described_class.carry_out!(operator: by, appoint: appoint, as: as, remove: remove, removal: removal, reason: reason)
  end

  it "appoints a member as admin, then removes the abusing admin" do
    intervene

    expect(trusted.reload.role.slug).to eq("admin")
    expect(abusing.reload).to have_attributes(discarded?: true, departure: "removed")
  end

  it "can remove them for cause instead" do
    intervene(removal: "removed_for_cause")

    expect(abusing.reload).to have_attributes(discarded?: true, departure: "removed_for_cause")
  end

  it "works when the abusing admin is the only owner, appointing the new owner first" do
    owner = community.memberships.find_by!(user: community_member(:owner))

    intervene(remove: owner, as: "owner")

    expect(trusted.reload.role.slug).to eq("owner")
    expect(owner.reload.discarded?).to be(true)
    expect(Membership.other_kept_owners(community.id, excluding: 0)).to contain_exactly(trusted)
  end

  it "changes nothing when removing the only owner would leave none" do
    owner = community.memberships.find_by!(user: community_member(:owner))

    expect { intervene(remove: owner, as: "admin") }.to raise_error(Membership::LastOwner)
    expect(trusted.reload.role.slug).to eq("member")
    expect(owner.reload.kept?).to be(true)
    expect(described_class.count).to eq(0)
  end

  it "is only for a current operator" do
    former = create(:user).tap { |user| Operatorship.grant!(user: user).revoke! }

    [ community_member, former ].each do |who|
      expect { intervene(by: who) }.to raise_error(ActiveRecord::RecordInvalid)
    end
    expect(abusing.reload.kept?).to be(true)
  end

  it "removes only an admin or owner, appoints only a current member of the same community, and not the same person" do
    elsewhere = create(:membership, workspace: create(:workspace))
    gone = community.memberships.find_by!(user: community_member).tap(&:leave!)
    plain_member = community.memberships.find_by!(user: community_member)

    [ { remove: plain_member }, { appoint: elsewhere }, { appoint: gone }, { appoint: abusing }, { as: "member" }, { removal: "left" } ]
      .each do |change|
        expect { intervene(**change) }.to raise_error(ActiveRecord::RecordInvalid), change.keys.inspect
      end
    expect(abusing.reload.kept?).to be(true)
  end

  describe "an operator who is a member of that community" do
    it "can't intervene there at all, for themselves or anyone else" do
      create(:membership, workspace: community, user: operator)
      self_membership = community.memberships.find_by!(user: operator)

      [ { appoint: self_membership }, {} ].each do |change|
        expect { intervene(**change) }.to raise_error(ActiveRecord::RecordInvalid), change.keys.inspect
      end
      expect(abusing.reload.kept?).to be(true)
    end

    it "may intervene once they have left it" do
      create(:membership, workspace: community, user: operator).leave!

      intervene

      expect(abusing.reload.discarded?).to be(true)
    end

    it "doesn't see another operator's intervention there" do
      other = create(:user).tap { |user| Operatorship.grant!(user: user) }
      record = intervene(by: other)
      create(:membership, workspace: community, user: operator)

      expect(Moderation::OperatorQueue.new(operator).interventions).to be_empty
      expect(Moderation::OperatorQueue.new(other).interventions).to eq([ record ])
    end
  end

  describe "the appointment" do
    it "only ever raises the appointee's role, never lowers or repeats it" do
      owner = community.memberships.find_by!(user: community_member(:owner))
      admin = community.memberships.find_by!(user: community_member(:admin))

      [ [ owner, "admin" ], [ owner, "owner" ], [ admin, "admin" ] ].each do |appointee, as|
        expect { intervene(appoint: appointee, as: as) }.to raise_error(ActiveRecord::RecordInvalid), [ appointee.role.slug, as ].inspect
      end
      intervene(appoint: admin, as: "owner")
      expect(admin.reload.role.slug).to eq("owner")
    end
  end

  describe "checks re-read inside the transaction" do
    def refused_after(&change)
      appoint = community.memberships.find(trusted.id)
      remove = community.memberships.find(abusing.id)
      change.call

      expect { intervene(appoint: appoint, remove: remove) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(described_class.count).to eq(0)
    end

    it "refuses when the abusing admin left since they were read" do
      refused_after { Membership.find(abusing.id).leave! }
    end

    it "refuses when the abusing admin was demoted since they were read" do
      refused_after { Membership.find(abusing.id).change_role!(Role.system_default!("member")) }
    end

    it "refuses when the appointee left since they were read" do
      refused_after { Membership.find(trusted.id).leave! }
    end

    it "rolls everything back, with no audit row, when the removal didn't happen" do
      [ trusted, operator ]
      allow(abusing).to receive(:deactivate!).and_return(nil)

      expect { intervene }.to raise_error(OperatorIntervention::NotRemoved)
      expect(trusted.reload.role.slug).to eq("member")
      expect(ActivityLog.where(action: "operator_intervention.created")).to be_empty
      expect(described_class.count).to eq(0)
    end
  end

  it "needs a reason, kept encrypted for the operators" do
    expect { intervene(reason: " ") }.to raise_error(ActiveRecord::RecordInvalid)

    record = intervene
    raw = described_class.connection.select_value("SELECT reason FROM operator_interventions WHERE id = #{record.id}")
    expect(record.reason).to eq("Took over the community to harass a member")
    expect(raw).not_to include("harass")
  end

  it "is logged for the operators, and shown to the community's admins without the reason" do
    other_admin = community_member(:admin)
    record = intervene(removal: "removed_for_cause")

    entry = ActivityLog.find_by!(trackable: record, action: "operator_intervention.created")
    expect(ActivityLog.for_operations_feed).to include(entry)
    expect(entry).to have_attributes(visibility: "admin", workspace_id: community.id)
    expect(entry.metadata).to eq("appointed_id" => trusted.user_id, "as" => "admin", "removed_id" => abusing.user_id, "removal" => "removed_for_cause")
    [ trusted.user, other_admin ].each do |admin|
      expect(Moderation::Log.new(community, admin).entries).to include(entry)
    end
    expect(ActivityLog.where(workspace: community).map(&:metadata).to_s).not_to include("harass")
  end

  it "rolls everything back when its audit row can't be written" do
    [ trusted, abusing, operator ]
    allow(ActivityLog).to receive(:create!).and_raise(ActiveRecord::ActiveRecordError)

    expect { intervene }.to raise_error(ActiveRecord::ActiveRecordError)
    expect(trusted.reload.role.slug).to eq("member")
    expect(abusing.reload.kept?).to be(true)
  end

  it "is the operators' to read, reason and all" do
    record = intervene

    expect(Moderation::OperatorQueue.new(operator).interventions).to eq([ record ])
    expect(Moderation::OperatorQueue.new(trusted.user).interventions).to be_empty
  end

  describe OperatorInterventionPolicy do
    it "lets a current operator intervene, and nobody else" do
      expect([ operator, abusing.user, trusted.user ].map { |user| described_class.new(user, OperatorIntervention).create? })
        .to eq([ true, false, false ])
    end
  end
end
