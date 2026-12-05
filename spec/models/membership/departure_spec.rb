require "rails_helper"

RSpec.describe Membership, type: :model do
  describe "how someone left" do
    it "records leaving, with their name kept unless they ask otherwise" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)

      membership.leave!

      expect(membership.reload).to have_attributes(discarded?: true, departure: "left", name_removed?: false)
    end

    it "records the choice to remove their name" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)

      membership.leave!(remove_name: true)

      expect(membership.reload).to have_attributes(departure: "left", name_removed?: true)
    end

    it "records removal when someone else ends the membership" do
      community = create(:workspace, max_members: 20)
      admin = create(:membership, :admin, workspace: community).user
      membership = create(:membership, workspace: community)

      membership.deactivate!(removed_by: admin)

      expect(membership.reload).to have_attributes(departure: "removed", name_removed?: false)
    end

    it "records leaving when the template's own door is used by the member themselves" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)
      person = membership.user

      membership.deactivate!(removed_by: person)

      expect(membership.reload.departure).to eq("left")
    end

    it "treats an ending with no one named as a removal" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)

      membership.deactivate!

      expect(membership.reload.departure).to eq("removed")
    end

    it "clears how they left, and their name choice, when they come back" do
      community = create(:workspace, max_members: 20)
      admin = create(:membership, :admin, workspace: community).user
      membership = create(:membership, workspace: community)

      membership.leave!(remove_name: true)

      membership.reactivate!(granted_by: admin)

      expect(membership.reload).to have_attributes(kept?: true, departure: nil, name_removed?: false)
    end

    it "keeps how they left, and their name choice, out of the community's activity feed" do
      community = create(:workspace, max_members: 20)
      admin = create(:membership, :admin, workspace: community).user
      membership = create(:membership, workspace: community)

      membership.leave!(remove_name: true)
      membership.reactivate!(granted_by: admin)

      changes = ActivityLog.where(trackable: membership, action: "membership.updated").map { |row| row.metadata["changes"] }
      expect(changes).to all(include("discarded_at"))
      expect(changes.flat_map(&:keys)).not_to include("departure", "name_removed")
    end

    it "changes nothing when someone already gone leaves again" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)

      membership.leave!

      membership.leave!(remove_name: true)

      expect(membership).to have_attributes(name_removed?: false, changed?: false)
    end

    it "keeps an owner who is the last one from leaving" do
      owner = create(:membership, :owner, workspace: create(:workspace))

      expect { owner.leave! }.to raise_error(Membership::LastOwner)
      expect(owner.reload).to have_attributes(kept?: true, departure: nil)
    end

    it "refuses, in the database, a departure on someone still a member" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)

      expect { membership.update_column(:departure, "left") }.to raise_error(ActiveRecord::StatementInvalid, /departure/)
    end

    it "refuses, in the database, a departure it doesn't know" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)

      membership.leave!

      expect { membership.update_column(:departure, "vanished") }.to raise_error(ActiveRecord::StatementInvalid, /departure/)
    end
  end

  describe "mentions naming the person, when they go" do
    it "turns their pending mentions in this community unnamed, as of when they left" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)
      person = membership.user
      author = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      mention = resource.mention(person: person, by: author)
      expect(mention.expires_at).to be_present

      travel(3.days) { membership.leave! }

      expect(mention.reload).to have_attributes(state: "unnamed", expires_at: nil)
      expect(mention.state_changed_at).to be_within(1.minute).of(3.days.from_now)
    end

    it "does the same when an admin removes them" do
      community = create(:workspace, max_members: 20)
      admin = create(:membership, :admin, workspace: community).user
      membership = create(:membership, workspace: community)
      person = membership.user
      author = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      mention = resource.mention(person: person, by: author)

      membership.deactivate!(removed_by: admin)

      expect(mention.reload.state).to eq("unnamed")
    end

    it "leaves their approved mentions approved" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)
      person = membership.user
      author = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      mention = resource.mention(person: person, by: author)
      mention.approve!

      membership.leave!

      expect(mention.reload.state).to eq("approved")
    end

    it "leaves their pending mentions in another community alone" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)
      person = membership.user

      elsewhere = create(:workspace)
      create(:membership, workspace: elsewhere, user: person)
      other_author = create(:membership, workspace: elsewhere).user
      other_resource = create(:memory, workspace: elsewhere, author: other_author, visibility: "community").resources.first
      mention = other_resource.mention(person: person, by: other_author)

      membership.leave!

      expect(mention.reload.state).to eq("pending")
    end

    it "leaves other people's pending mentions alone" do
      community = create(:workspace, max_members: 20)
      membership = create(:membership, workspace: community)
      author = create(:membership, workspace: community).user
      resource = create(:memory, workspace: community, author: author, visibility: "community").resources.first

      someone = create(:membership, workspace: community).user
      mention = resource.mention(person: someone, by: author)

      membership.leave!

      expect(mention.reload.state).to eq("pending")
    end
  end
end
