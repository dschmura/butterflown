require "rails_helper"

RSpec.describe Membership, type: :model do
  def community_with_admin
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    [ community, create(:membership, :admin, workspace: community).user ]
  end

  def memory_of(author, community, **attributes)
    create(:memory, workspace: community, author: author, visibility: "community", **attributes)
  end

  # Someone removed for cause, with a named and an anonymous memory, beside an onlooker's memory.
  def removed_with_memories
    community, admin = community_with_admin
    onlooker = create(:membership, workspace: community).user
    membership = create(:membership, workspace: community)
    named = memory_of(membership.user, community)
    anonymous = memory_of(membership.user, community, anonymous: true)
    someone_elses = memory_of(onlooker, community)
    membership.remove_for_cause!(by: admin, reason: "Threats")
    { admin:, onlooker:, membership:, named:, anonymous:, someone_elses: }
  end

  describe "#clear_memories_for_cause! with items open about what it clears" do
    it "closes the open flags and requests about what it cleared, so no reveal can follow, and leaves the rest open" do
      community, admin = community_with_admin
      onlooker = create(:membership, workspace: community).user
      membership = create(:membership, workspace: community)
      person = membership.user
      named = memory_of(person, community)
      anonymous = memory_of(person, community, anonymous: true)
      someone_elses = memory_of(onlooker, community)
      create(:membership, :admin, workspace: community)
      on_anonymous = Flag.create!(flaggable: anonymous, flagger: onlooker, reason: "x")
      on_words = RemovalRequest.create!(memory_resource: named.resources.first, requester: onlooker, recipients: "admins", reason: "x")
      elsewhere = Flag.create!(flaggable: someone_elses, flagger: person, reason: "x")
      membership.remove_for_cause!(by: admin, reason: "Threats")

      membership.clear_memories_for_cause!(by: admin)

      expect([ on_anonymous.reload, on_words.reload ]).to all(have_attributes(outcome: "removed"))
      expect(elsewhere.reload).to be_open
      expect { anonymous.reveal_author_to!(admin, reason: "x", through: on_anonymous) }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe "#clear_memories_for_cause!" do
    it "deletes every memory they posted here, anonymous ones too, without listing which" do
      removed_with_memories => { admin:, onlooker:, membership:, named:, anonymous:, someone_elses: }

      membership.clear_memories_for_cause!(by: admin)

      expect(Memory.kept.where(id: [ named, anonymous ])).to be_empty
      expect(Memory.visible_to(onlooker)).to contain_exactly(someone_elses)
    end

    it "logs the clearing by who did it, with no count, where only admins read it" do
      removed_with_memories => { admin:, membership: }

      membership.clear_memories_for_cause!(by: admin)

      entry = ActivityLog.find_by!(action: "membership.memories_cleared")
      expect(entry).to have_attributes(visibility: "admin", actor: admin)
      expect(entry.metadata).to eq("cleared_by" => admin.id)
    end

    it "rolls the clearing back when its audit row can't be written" do
      removed_with_memories => { admin:, membership:, named:, anonymous: }
      allow(ActivityLog).to receive(:create!).and_raise(ActiveRecord::ActiveRecordError)

      expect { membership.clear_memories_for_cause!(by: admin) }.to raise_error(ActiveRecord::ActiveRecordError)
      expect(Memory.kept.where(id: [ named, anonymous ]).count).to eq(2)
    end

    it "leaves their memories in another community alone" do
      removed_with_memories => { admin:, membership: }
      elsewhere = create(:workspace)
      create(:membership, workspace: elsewhere, user: membership.user)
      theirs = create(:memory, workspace: elsewhere, author: membership.user, visibility: "community")

      membership.clear_memories_for_cause!(by: admin)

      expect(theirs.reload.discarded_at).to be_nil
    end
  end

  it "refuses to clear the memories of someone not removed for cause" do
    community, admin = community_with_admin
    membership = create(:membership, workspace: community)
    membership.leave!

    expect { membership.clear_memories_for_cause!(by: admin) }.to raise_error(Membership::NotRemovedForCause)
  end
end
