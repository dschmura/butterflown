require "rails_helper"

RSpec.describe User, type: :model do
  def memory_of(author, workspace, visibility)
    create(:memory, workspace: workspace, author: author, visibility: visibility)
  end

  def delete_after_the_hold(user, remove_name: false)
    user.request_deletion!(remove_name: remove_name)
    user.complete_deletion!(now: User::DELETION_HELD_FOR.from_now + 1.minute)
  end

  describe "#request_deletion!" do
    it "leaves every community at once, as someone who left" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      here = create(:membership, workspace: community, user: person)
      there = create(:membership, workspace: other_community, user: person)

      person.request_deletion!

      expect([ here, there ].map(&:reload)).to all(have_attributes(discarded?: true, departure: "left"))
      expect(person.reload).to have_attributes(deletion_pending?: true, deleted?: false)
    end

    it "removes their name from what they shared at once, when they ask" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      shared = memory_of(person, community, "community")

      person.request_deletion!(remove_name: true)

      expect(shared.reload.credit).to have_attributes(name: nil, former_member?: true)
    end

    it "signs them out everywhere, and keeps what they sign in with so they can cancel" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      person.sessions.create!(user_agent: "test", ip_address: "127.0.0.1", last_active_at: Time.current)

      person.request_deletion!

      expect(person.sessions.count).to eq(0)
      expect(person.reload).to have_attributes(email_address: "wren@example.test", suspended?: false)
      expect(person.authentications.count).to be_positive
    end

    it "keeps their private memories through the hold" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      private_memory = memory_of(person, community, "only_me")

      person.request_deletion!

      expect(Memory.exists?(private_memory.id)).to be(true)
    end

    it "refuses, and changes nothing, while they are a community's only owner" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      here = create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      create(:membership, :owner, workspace: create(:workspace), user: person)

      expect { person.request_deletion! }.to raise_error(Membership::LastOwner)
      expect(person.reload.deletion_pending?).to be(false)
      expect(here.reload.kept?).to be(true)
    end

    it "goes ahead when the community has another owner" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      owned = create(:workspace)
      create(:membership, :owner, workspace: owned, user: person)
      create(:membership, :owner, workspace: owned)

      person.request_deletion!

      expect(person.reload.deletion_pending?).to be(true)
    end

    it "doesn't restart the clock when asked again" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      person.request_deletion!
      requested_at = person.reload.deletion_requested_at

      travel(1.day) { person.request_deletion!(remove_name: true) }

      expect(person.reload).to have_attributes(deletion_requested_at: requested_at, deletion_removes_name: false)
    end
  end

  describe "#cancel_deletion!" do
    it "brings them back to every community the request took them out of, by name" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      here = create(:membership, workspace: community, user: person)
      there = create(:membership, workspace: other_community, user: person)

      person.request_deletion!(remove_name: true)

      person.cancel_deletion!

      expect([ here, there ].map(&:reload)).to all(have_attributes(kept?: true, departure: nil, name_removed?: false))
      expect(person.reload).to have_attributes(deletion_pending?: false, deletion_removes_name: false)
    end

    it "skips a community that was deleted, suspended or filled up during the hold" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      here = create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      deleted, suspended, full = Array.new(3) { create(:workspace, max_members: 2) }
      memberships = [ deleted, suspended, full ].map { |workspace| create(:membership, workspace: workspace, user: person) }
      person.request_deletion!
      deleted.update_column(:discarded_at, Time.current)
      suspended.update_column(:suspended_at, Time.current)
      create_list(:membership, 2, workspace: full)

      person.cancel_deletion!

      expect(memberships.map(&:reload)).to all(have_attributes(discarded?: true))
      expect(here.reload.kept?).to be(true)
    end

    it "leaves alone a community they had left before asking" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      left_before = create(:membership, workspace: create(:workspace), user: person).tap(&:leave!)
      travel(1.minute) { person.request_deletion! }

      person.cancel_deletion!

      expect(left_before.reload.discarded?).to be(true)
    end

    it "does nothing for an account that isn't pending deletion" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      here = create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      expect { person.cancel_deletion! }.not_to(change { [ person.reload.attributes, here.reload.attributes ] })
    end
  end

  describe ".deletion_due" do
    it "finds accounts whose 30 days are up, and no others" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      person.request_deletion!
      later = create(:user)
      travel(1.day) { later.request_deletion! }

      expect(User.deletion_due(now: 30.days.from_now + 1.minute)).to contain_exactly(person)
      expect(User.deletion_due(now: 30.days.from_now - 1.minute)).to be_empty
    end
  end

  describe "#complete_deletion!" do
    it "deletes their photos that no memory has, and leaves one they shared, without its original", :photos, community_members: true do
      community = create(:workspace, max_members: 20)
      person = member_in(community)
      shared = photo_on(memory_of(person, community, "community"), by: person).owned_photo
      private_one = photo_on(memory_of(person, community, "only_me"), by: person).owned_photo
      loose = photo_on(memory_of(person, community, "community"), by: person).tap(&:destroy!).owned_photo

      delete_after_the_hold(person)

      expect(Photo.where(id: [ shared, private_one, loose ])).to eq([ shared ])
      expect(shared.reload.image).to be_attached
      expect(shared.image_original).not_to be_attached
    end

    it "still completes for an account an operator suspended during the hold" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      person.request_deletion!
      person.suspend!(by: create(:user, :operator))

      person.complete_deletion!(now: User::DELETION_HELD_FOR.from_now + 1.minute)

      expect(person.reload).to have_attributes(deleted?: true, suspended_at: be_present)
    end

    it "does nothing before the 30 days are up" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      person.request_deletion!

      person.complete_deletion!(now: 29.days.from_now)

      expect(person.reload).to have_attributes(deleted?: false, email_address: "wren@example.test")
    end

    it "does nothing once they cancelled" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      person.request_deletion!
      person.cancel_deletion!

      person.complete_deletion!(now: 31.days.from_now)

      expect(person.reload.deleted?).to be(false)
    end

    it "keeps shared memories, credited by name to a former member" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)
      neighbour = create(:membership, workspace: community).user

      shared = memory_of(person, community, "community")

      delete_after_the_hold(person)

      expect(Memory.visible_to(neighbour)).to include(shared)
      expect(shared.reload.credit).to have_attributes(name: "Wren Hollis", former_member?: true)
    end

    it "deletes private memories, in every community, with their resources" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      private_here = memory_of(person, community, "only_me")
      private_there = memory_of(person, other_community, "only_me")

      expect { delete_after_the_hold(person) }.to change(MemoryResource, :count).by(-2)
      expect(Memory.where(id: [ private_here, private_there ])).to be_empty
    end

    it "removes their name everywhere when they asked, including communities they had already left" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      here = create(:membership, workspace: community, user: person)
      there = create(:membership, workspace: other_community, user: person)

      left_before = create(:membership, workspace: create(:workspace), user: person).tap(&:leave!)
      shared = memory_of(person, community, "community")

      delete_after_the_hold(person, remove_name: true)

      expect([ here, there, left_before ].map(&:reload)).to all(have_attributes(name_removed?: true))
      expect(shared.reload.credit).to have_attributes(name: nil, former_member?: true)
      expect(person.reload).to have_attributes(first_name: nil, last_name: nil)
    end

    it "keeps their name on the account when they didn't ask to remove it" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      delete_after_the_hold(person)

      expect(person.reload.full_name).to eq("Wren Hollis")
    end

    it "takes them out again of a community an admin brought them back to during the hold" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      here = create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      person.request_deletion!
      here.reactivate!(granted_by: create(:membership, :admin, workspace: community).user)

      person.complete_deletion!(now: 31.days.from_now)

      expect(here.reload).to have_attributes(discarded?: true, departure: "left")
    end

    it "unnames pending mentions naming them, and keeps approved ones and the mentions they made" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)
      neighbour = create(:membership, workspace: community).user

      pending = memory_of(neighbour, community, "community").resources.first.mention(person: person, by: neighbour)
      approved = memory_of(neighbour, community, "community").resources.first.mention(person: person, by: neighbour).tap(&:approve!)
      their_own = memory_of(person, community, "community").resources.first.mention(person: neighbour, by: person)

      delete_after_the_hold(person)

      expect(pending.reload.state).to eq("unnamed")
      expect(approved.reload.state).to eq("approved")
      expect(Mention.exists?(their_own.id)).to be(true)
    end

    it "leaves nothing to sign in with, and frees the email for a new account" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      create(:webauthn_credential, user: person)
      expect([ person.authentications, person.webauthn_credentials ].map(&:count)).to all(be_positive)

      delete_after_the_hold(person)

      expect(person.reload).to have_attributes(deleted?: true, deletion_pending?: false, password_digest: nil, pending_email: nil, webauthn_handle: nil)
      expect(person.email_address).not_to include("wren")
      expect([ person.sessions, person.authentications, person.webauthn_credentials ].map(&:count)).to all(eq(0))
      expect(User.find_by(email_address: "wren@example.test")).to be_nil
      expect(PasswordSignIn.new(email_address: "wren@example.test", password: "a long passphrase here").user).to be_nil
      expect(create(:user, email_address: "wren@example.test").id).not_to eq(person.id)
    end

    it "refuses a sign-in or session that raced the deletion, as every guard asks suspended?" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      delete_after_the_hold(person)

      expect(person.reload.suspended?).to be(true)
    end

    it "revokes pending invitations and magic links sent to the old email, so it can't rejoin a new account" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      invitation = create(:invitation, invitable: community, email: "wren@example.test")
      MagicLinkToken.create_for_email("wren@example.test")

      delete_after_the_hold(person)

      expect(invitation.reload.status).to eq("revoked")
      expect(MagicLinkToken.where(email: "wren@example.test")).to be_empty
    end

    it "ends what the account was granted: operator status, client access, being named on memories" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)
      neighbour = create(:membership, workspace: community).user

      operatorship = Operatorship.grant!(user: person)
      create(:client_access, user: person)
      expect(person.client_accesses.count).to eq(1)
      named_on = memory_of(neighbour, community, "specific_people").tap { |memory| memory.accesses.create!(user: person) }
      memory_of(neighbour, community, "community").resources.first.hide_for!(person)

      create(:longer_video_request, user: person)
      delete_after_the_hold(person)

      expect(operatorship.reload.discarded?).to be(true)
      expect(person.client_accesses.count).to eq(0)
      expect(named_on.accesses.where(user: person)).to be_empty
      expect(PersonalHide.where(user: person)).to be_empty
      expect(LongerVideoRequest.where(user: person)).to be_empty
    end

    it "takes their name off their personal workspace when they asked" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      workspace = person.personal_workspace
      skip "the factory user has no personal workspace" if workspace.nil?

      delete_after_the_hold(person, remove_name: true)

      expect(workspace.reload.name).not_to include("Wren")
    end

    it "takes their picture with it" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      person.avatar.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")), filename: "a.png", content_type: "image/png")

      delete_after_the_hold(person)

      expect(person.reload.avatar).not_to be_attached
    end

    it "gives every tombstone its own placeholder email, unrelated to the old one" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      other = create(:user)
      [ person, other ].each { |user| delete_after_the_hold(user) }

      expect(person.reload.email_address).not_to eq(other.reload.email_address)
    end

    it "keeps a removal for cause as it was, with their named memories still hidden" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      here = create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)
      neighbour = create(:membership, workspace: community).user

      admin = create(:membership, :admin, workspace: community).user
      shared = memory_of(person, community, "community")
      here.remove_for_cause!(by: admin, reason: "Threats")

      delete_after_the_hold(person)

      expect(here.reload.departure).to eq("removed_for_cause")
      expect(Memory.visible_to(neighbour)).not_to include(shared)
    end

    it "does nothing the second time" do
      community = create(:workspace, max_members: 20)
      other_community = create(:workspace, max_members: 20)
      person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
      create(:membership, workspace: community, user: person)
      create(:membership, workspace: other_community, user: person)

      delete_after_the_hold(person)

      expect { person.complete_deletion!(now: 60.days.from_now) }.not_to(change { person.reload.attributes })
    end
  end

  it "never lets a deleted account's row be destroyed, which would take approved mentions with it" do
    community = create(:workspace, max_members: 20)
    other_community = create(:workspace, max_members: 20)
    person = create(:user, first_name: "Wren", last_name: "Hollis", email_address: "wren@example.test", password: "a long passphrase here")
    create(:membership, workspace: community, user: person)
    create(:membership, workspace: other_community, user: person)

    delete_after_the_hold(person)

    expect(person.reload.destroy).to be(false)
    expect(User.exists?(person.id)).to be(true)
  end
end
