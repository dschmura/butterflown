require "rails_helper"

RSpec.describe Membership, type: :model do
  # A member about to be removed for cause, an admin to do it and an onlooker.
  def cast
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    onlooker = create(:membership, workspace: community).user
    membership = create(:membership, workspace: community)
    { community:, admin:, onlooker:, membership:, person: membership.user }
  end

  def remove_for_cause(membership, by:, reason: "Repeated harassment after two warnings")
    membership.remove_for_cause!(by: by, reason: reason)
  end

  describe "#remove_for_cause!" do
    it "ends the membership and records the cause" do
      cast => { admin:, membership: }

      remove_for_cause(membership, by: admin)

      expect(membership.reload).to have_attributes(discarded?: true, departure: "removed_for_cause")
    end

    it "puts the reason in the audit log, where only admins see it" do
      cast => { admin:, membership: }

      remove_for_cause(membership, by: admin)

      entry = ActivityLog.find_by!(trackable: membership, action: "membership.removed_for_cause")
      expect(entry).to have_attributes(visibility: "admin", metadata: include("reason" => "Repeated harassment after two warnings"))
    end

    it "keeps the reason and the cause out of what the community's feed shows" do
      cast => { admin:, membership: }

      remove_for_cause(membership, by: admin)

      community_rows = ActivityLog.where(trackable: membership).where.not(visibility: "admin")
      expect(community_rows.map(&:metadata).to_s).not_to include("harassment", "removed_for_cause")
    end

    it "requires a reason, and changes nothing without one" do
      cast => { admin:, membership: }

      expect { remove_for_cause(membership, by: admin, reason: " ") }.to raise_error(ActiveRecord::RecordInvalid, /reason/i)
      expect(membership.reload).to have_attributes(kept?: true, departure: nil)
    end

    it "applies to someone who already left, so leaving first can't dodge it" do
      cast => { community:, admin:, onlooker:, membership:, person: }

      shared = create(:memory, workspace: community, author: person, visibility: "community")
      invitation = create(:invitation, invitable: community, email: person.email_address, invited_by: admin)
      membership.leave!

      remove_for_cause(membership, by: admin)

      expect(membership.reload).to have_attributes(discarded?: true, departure: "removed_for_cause")
      expect(ActivityLog.where(trackable: membership, action: "membership.removed_for_cause")).to exist
      expect(Memory.visible_to(onlooker)).not_to include(shared)
      expect(invitation.reload.status).to eq("revoked")
    end

    it "keeps someone who asked to delete their account from cancelling their way back in" do
      cast => { admin:, membership:, person: }

      person.request_deletion!
      membership.reload
      remove_for_cause(membership, by: admin)

      person.cancel_deletion!

      expect(membership.reload).to have_attributes(discarded?: true, departure: "removed_for_cause")
    end

    it "changes nothing the second time" do
      cast => { admin:, membership: }

      remove_for_cause(membership, by: admin)

      expect { remove_for_cause(membership, by: admin, reason: "Something else") }
        .not_to(change { ActivityLog.where(trackable: membership, action: "membership.removed_for_cause").count })
    end
  end

  describe "invitations already sent" do
    it "revokes the pending ones addressed to them, here and in this community's projects" do
      cast => { community:, admin:, membership:, person: }

      to_community = create(:invitation, invitable: community, email: person.email_address, invited_by: admin)
      to_project = create(:invitation, invitable: create(:project, workspace: community), email: person.email_address, invited_by: admin)

      remove_for_cause(membership, by: admin)

      expect([ to_community, to_project ].map { |invitation| invitation.reload.status }).to all(eq("revoked"))
    end

    it "leaves invitations to anyone else, or to another community, alone" do
      cast => { community:, admin:, membership:, person: }

      someone_else = create(:invitation, invitable: community, invited_by: admin)
      elsewhere = create(:invitation, invitable: create(:workspace), email: person.email_address)

      remove_for_cause(membership, by: admin)

      expect([ someone_else, elsewhere ].map { |invitation| invitation.reload.status }).to all(eq("pending"))
    end
  end

  describe "coming back" do
    def removed = cast.tap { |cast| remove_for_cause(cast[:membership], by: cast[:admin]) }

    def still_removed(membership)
      expect(membership.reload).to have_attributes(discarded?: true, departure: "removed_for_cause")
    end

    it "refuses an admin's email invitation, accepted" do
      removed => { community:, admin:, membership:, person: }

      invitation = create(:invitation, invitable: community, email: "new-#{person.id}@example.test", invited_by: admin)

      expect { invitation.accept!(person) }.to raise_error(Workspace::NotAdmittableError)
      still_removed(membership)
    end

    it "refuses an admin's magic-link invitation, accepted" do
      removed => { community:, admin:, membership:, person: }

      invitation = create(:invitation, :magic_link, invitable: community, invited_by: admin)

      expect { invitation.accept!(person) }.to raise_error(Workspace::NotAdmittableError)
      still_removed(membership)
    end

    it "refuses a join link" do
      removed => { community:, admin:, membership:, person: }

      allow(Rails.configuration.x.signup).to receive(:permitted_join_strategies).and_return(%i[invite open_link])
      community.update!(personal: false, join_policy: "open_link")
      link = WorkspaceJoinLink.create!(workspace: community, created_by: admin)

      expect { link.admit(person) }.to raise_error(Workspace::NotAdmittableError)
      still_removed(membership)
    end

    it "refuses an invitation to one of this community's projects" do
      removed => { community:, admin:, membership:, person: }

      project = create(:project, workspace: community)
      invitation = create(:invitation, :magic_link, invitable: project, invited_by: admin, project_role: "editor")

      expect { invitation.accept!(person) }.to raise_error(Workspace::NotAdmittableError)
      still_removed(membership)
      expect(project.project_memberships.exists?(user: person)).to be(false)
    end

    it "refuses a client invitation to one of this community's projects" do
      removed => { community:, admin:, person: }

      project = create(:project, workspace: community, clientside_enabled: true)
      invitation = create(:invitation, :client, :magic_link, invitable: project, invited_by: admin)

      expect { invitation.accept!(person) }.to raise_error(Invitation::NotAcceptable)
      expect(project.client_accesses.exists?(user: person)).to be(false)
    end

    it "revokes a pending client invitation to them at the removal" do
      removed => { community:, admin:, membership:, person: }

      project = create(:project, workspace: community, clientside_enabled: true)
      membership.reload.reactivate!(granted_by: admin)
      invitation = create(:invitation, :client, invitable: project, invited_by: admin, email: person.email_address)

      membership.reload.remove_for_cause!(by: admin, reason: "Threats again")

      expect(invitation.reload.status).to eq("revoked")
    end

    it "lets an admin reactivate them from the members screen, clearing the cause" do
      removed => { admin:, membership: }

      membership.reload.reactivate!(granted_by: admin)

      expect(membership.reload).to have_attributes(kept?: true, departure: nil)
    end

    it "refuses a reactivation by anyone who isn't an admin here" do
      removed => { onlooker:, membership: }

      outsider = create(:membership, :admin, workspace: create(:workspace)).user

      [ onlooker, outsider ].each do |granter|
        expect { membership.reload.reactivate!(granted_by: granter) }.to raise_error(ActiveRecord::RecordInvalid, /removed for cause/i)
      end
    end

    it "leaves admission alone for someone who simply left" do
      removed => { community: }

      someone = create(:membership, workspace: community).tap(&:leave!)

      community.admit(someone.user, role: Role.system_default!("member"), self_join: true)

      expect(someone.reload.kept?).to be(true)
    end
  end

  describe "their memories" do
    # Every kind of memory they could leave, beside someone else's.
    def with_memories
      cast.tap do |cast|
        community, person, onlooker = cast.values_at(:community, :person, :onlooker)
        cast[:shared] = create(:memory, workspace: community, author: person, visibility: "community")
        cast[:anonymous] = create(:memory, workspace: community, author: person, visibility: "community", anonymous: true)
        cast[:named] = create(:memory, workspace: community, author: person, visibility: "specific_people").tap do |memory|
          memory.accesses.create!(user: onlooker)
        end
        cast[:private_memory] = create(:memory, workspace: community, author: person, visibility: "only_me")
        cast[:someone_elses] = create(:memory, workspace: community, author: onlooker, visibility: "community")
      end
    end

    it "hides the ones with their name on from the community, admins included" do
      with_memories => { admin:, onlooker:, membership:, anonymous:, someone_elses: }

      remove_for_cause(membership, by: admin)

      [ onlooker, admin ].each do |viewer|
        expect(Memory.visible_to(viewer)).to contain_exactly(anonymous, someone_elses)
      end
    end

    it "keeps an anonymous one where it was, or its vanishing would point at its author" do
      with_memories => { admin:, onlooker:, membership:, anonymous: }

      expect { remove_for_cause(membership, by: admin) }.not_to(change { Memory.visible_to(onlooker).include?(anonymous) }.from(true))
    end

    it "shows them again once an admin brings the person back" do
      with_memories => { admin:, onlooker:, membership:, shared:, anonymous:, named:, someone_elses: }

      remove_for_cause(membership, by: admin)
      membership.reload.reactivate!(granted_by: admin)

      expect(Memory.visible_to(onlooker)).to contain_exactly(shared, anonymous, named, someone_elses)
    end

    it "leaves their memories in another community alone" do
      with_memories => { community:, admin:, membership:, person: }

      elsewhere = create(:workspace)
      create(:membership, workspace: elsewhere, user: person)
      reader = create(:membership, workspace: elsewhere).user
      theirs_elsewhere = create(:memory, workspace: elsewhere, author: person, visibility: "community")

      remove_for_cause(membership, by: admin)

      expect(Memory.visible_to(reader)).to contain_exactly(theirs_elsewhere)
    end

    it "keeps them on the person's exit page, to download, for 90 days" do
      with_memories => { admin:, membership:, person:, shared:, anonymous:, named:, private_memory: }

      remove_for_cause(membership, by: admin)

      expect(Memory.on_exit_page_of(person)).to contain_exactly(shared, anonymous, named, private_memory)
    end

    it "holds them on the exit page for 90 days, to the second" do
      with_memories => { admin:, membership:, person: }

      remove_for_cause(membership, by: admin)
      removed_at = membership.reload.discarded_at
      hold = Memory::LeftBehind::HELD_FOR

      on_page = [ hold - 1.second, hold, hold + 1.second ].map { |elapsed| Memory.on_exit_page_of(person, now: removed_at + elapsed).count }

      expect(on_page).to eq([ 4, 0, 0 ])
    end

    it "purges the private one once the 90 days are up, to the second, and not before" do
      with_memories => { admin:, membership:, private_memory: }

      remove_for_cause(membership, by: admin)
      removed_at = membership.reload.discarded_at
      hold = Memory::LeftBehind::HELD_FOR

      Memory.purge_left_behind(now: removed_at + hold - 1.second)
      expect(Memory.exists?(private_memory.id)).to be(true)

      Memory.purge_left_behind(now: removed_at + hold)
      expect(Memory.exists?(private_memory.id)).to be(false)
    end

    it "purges the private one after 90 days and holds the shared ones" do
      with_memories => { admin:, membership:, shared:, anonymous:, named:, private_memory: }

      remove_for_cause(membership, by: admin)

      Memory.purge_left_behind(now: 90.days.from_now + 1.minute)

      expect(Memory.where(id: [ shared, anonymous, named, private_memory ]))
        .to contain_exactly(shared, anonymous, named)
    end
  end
end
