require "rails_helper"

RSpec.describe Flag, type: :model, community_members: true do
  # An author's shared memory, someone to flag it, an onlooker and an admin.
  def cast
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = member_in(community, :admin)
    author = member_in(community)
    memory = create(:memory, workspace: community, author: author, visibility: "community")
    { community:, admin:, author:, flagger: member_in(community), onlooker: member_in(community), memory: }
  end

  def flag(target, by:, reason: "This names a child without asking")
    Flag.create!(flaggable: target, flagger: by, reason: reason)
  end

  describe "flagging" do
    it "takes a memory or one of its resources" do
      cast => { flagger:, onlooker:, memory: }

      expect([ flag(memory, by: flagger), flag(memory.resources.first, by: onlooker) ].map(&:flaggable)).to eq([ memory, memory.resources.first ])
    end

    it "needs a reason" do
      cast => { flagger:, memory: }

      expect { flag(memory, by: flagger, reason: "") }.to raise_error(ActiveRecord::RecordInvalid) { |error| expect(error.record.errors).to be_added(:reason, :blank) }
    end

    it "is open to anyone who can see it, and no one else" do
      cast => { community:, author:, flagger: }

      private_memory = create(:memory, workspace: community, author: author, visibility: "only_me")

      expect { flag(private_memory, by: flagger) }.to raise_error(ActiveRecord::RecordInvalid) { |error| expect(error.record.errors).to be_added(:flaggable, :not_visible) }
    end

    it "isn't for your own memory" do
      cast => { author:, memory: }

      expect { flag(memory, by: author) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "is once per person per item" do
      cast => { flagger:, memory: }

      flag(memory, by: flagger)

      expect { flag(memory, by: flagger) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "leaves the item in the flagger's sight" do
      cast => { flagger:, memory: }

      flag(memory, by: flagger)

      expect(Memory.visible_to(flagger)).to include(memory)
    end

    it "keeps its reason encrypted at rest" do
      cast => { flagger:, memory: }

      record = flag(memory, by: flagger)

      raw = Flag.connection.select_value("SELECT reason FROM flags WHERE id = #{record.id}")
      expect(raw).not_to include("child")
    end
  end

  describe "who handles it" do
    it "routes around an admin with a block involving the author, even on an anonymous memory" do
      cast => { community:, admin:, author:, flagger: }

      sage = member_in(community, :admin)
      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
      Block.create!(workspace: community, blocker: author, blocked: admin)

      expect(flag(anonymous, by: flagger).handlers).to contain_exactly(sage)
    end
  end

  describe "an anonymous memory's hidden author" do
    it "is part of a flag on someone else's perspective on it, so an admin they blocked is routed around" do
      cast => { community:, admin:, author:, flagger:, onlooker: }
      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

      sage = member_in(community, :admin)
      Block.create!(workspace: community, blocker: author, blocked: admin)
      perspective = create(:memory_resource, memory: anonymous, contributor: onlooker)

      record = flag(perspective, by: flagger)

      expect([ admin, sage ].map { |user| record.handled_by?(user) }).to eq([ false, true ])
    end
  end

  describe "on a comment" do
    def cruel_comment(memory, by:) = Comment.create!(commentable: memory, author: by, body: "Something cruel")

    it "flags a comment the flagger can see, and hides it, and only it, at once" do
      cast => { admin:, author:, flagger:, onlooker:, memory: }
      comment = cruel_comment(memory, by: onlooker)

      record = flag(comment, by: flagger)

      record.hide_now!(by: admin)

      expect(Comment.visible_to(author)).to be_empty
      expect(Comment.visible_to(onlooker)).to contain_exactly(comment)
      expect(MemoryResource.visible_to(author)).to match_array(memory.resources)
    end

    it "keeps it hidden once removed, and brings it back once kept" do
      cast => { admin:, flagger:, onlooker:, memory: }
      comment = cruel_comment(memory, by: onlooker)

      flag(comment, by: flagger).tap { |record| record.hide_now!(by: admin) }.resolve!("removed", by: admin)
      expect(comment.reload).to be_hidden

      other = Comment.create!(commentable: memory, author: onlooker, body: "Another")
      flag(other, by: flagger).tap { |record| record.hide_now!(by: admin) }.resolve!("kept", by: admin)
      expect(other.reload).not_to be_hidden
    end

    it "keeps who wrote it and routes around an admin with a block involving them" do
      cast => { community:, admin:, flagger:, onlooker:, memory: }
      comment = cruel_comment(memory, by: onlooker)

      sage = member_in(community, :admin)
      Block.create!(workspace: community, blocker: onlooker, blocked: admin)

      record = flag(comment, by: flagger)

      expect(record.flagged_author).to eq(onlooker)
      expect([ admin, sage ].map { |user| record.handled_by?(user) }).to eq([ false, true ])
    end

    it "isn't for a comment the flagger can't see, or their own" do
      cast => { community:, flagger:, onlooker:, memory: }
      comment = cruel_comment(memory, by: onlooker)

      memory.update!(visibility: "only_me")
      expect { flag(comment, by: flagger) }.to raise_error(ActiveRecord::RecordInvalid)

      memory.update!(visibility: "community")
      expect { flag(comment, by: onlooker) }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe "#hide_now!" do
    it "hides every resource of a flagged memory from everyone but its author, and logs it" do
      cast => { admin:, author:, flagger:, onlooker:, memory: }

      flag(memory, by: flagger).hide_now!(by: admin)

      expect(MemoryResource.visible_to(onlooker)).to be_empty
      expect(MemoryResource.visible_to(author)).to match_array(memory.resources)
      expect(ActivityLog.find_by!(action: "flag.hidden")).to have_attributes(visibility: "admin")
    end

    it "hides only the flagged resource" do
      cast => { admin:, flagger:, onlooker:, memory: }

      second = create(:memory_resource, memory: memory, contributor: onlooker)

      flag(memory.resources.first, by: flagger).hide_now!(by: admin)

      expect(MemoryResource.visible_to(flagger)).to contain_exactly(second)
    end
  end

  describe "#resolve!" do
    it "closes it, with who and how, and logs it without the reason" do
      cast => { admin:, flagger:, memory: }

      record = flag(memory, by: flagger)

      freeze_time do
        record.resolve!("removed", by: admin)

        expect(record.reload).to have_attributes(outcome: "removed", resolved_by: admin, resolved_at: Time.current, open?: false)
      end
      entry = ActivityLog.find_by!(action: "flag.resolved")
      expect(entry).to have_attributes(visibility: "admin")
      expect(entry.metadata.to_s).not_to include("child")
    end

    it "brings back what it hid when kept" do
      cast => { admin:, flagger:, onlooker:, memory: }

      record = flag(memory, by: flagger).tap { |f| f.hide_now!(by: admin) }

      record.resolve!("kept", by: admin)

      expect(MemoryResource.visible_to(onlooker)).to match_array(memory.resources)
    end

    it "keeps it hidden when removed" do
      cast => { admin:, flagger:, onlooker:, memory: }

      record = flag(memory, by: flagger).tap { |f| f.hide_now!(by: admin) }

      record.resolve!("removed", by: admin)

      expect(MemoryResource.visible_to(onlooker)).to be_empty
    end

    it "doesn't bring back a resource a removal request had removed" do
      cast => { admin:, flagger:, onlooker:, memory: }

      resource = memory.resources.first
      record = flag(resource, by: flagger)
      RemovalRequest.create!(memory_resource: resource, requester: onlooker, recipients: "admins", reason: "x").decide!("removed", by: admin)

      record.resolve!("kept", by: admin)

      expect(resource.reload).to be_hidden
    end

    it "resolves only once" do
      cast => { admin:, flagger:, memory: }

      record = flag(memory, by: flagger).tap { |f| f.resolve!("kept", by: admin) }

      expect { record.resolve!("removed", by: admin) }.to raise_error(Flag::AlreadyResolved)
    end

    it "brings back what it hid when changed, as when kept" do
      cast => { admin:, flagger:, onlooker:, memory: }

      record = flag(memory, by: flagger).tap { |f| f.hide_now!(by: admin) }

      record.resolve!("changed", by: admin)

      expect(MemoryResource.visible_to(onlooker)).to match_array(memory.resources)
    end

    it "takes it out of sight when removed, even with no urgent hide before" do
      cast => { admin:, author:, flagger:, onlooker:, memory: }

      flag(memory, by: flagger).resolve!("removed", by: admin)

      expect(MemoryResource.visible_to(onlooker)).to be_empty
      expect(MemoryResource.visible_to(author)).to match_array(memory.resources)
    end

    it "closes only as removed, changed or kept, like a removal request" do
      cast => { admin:, flagger:, memory: }

      expect { flag(memory, by: flagger).resolve!("acted", by: admin) }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe ".hide_directly!" do
    it "lets an admin hide what they came across themselves, by flagging it in their own name" do
      cast => { admin:, onlooker:, memory: }

      record = Flag.hide_directly!(memory, by: admin, reason: "Shows a home address")

      expect(record).to have_attributes(flagger: admin, open?: true, hid_at: be_present)
      expect(MemoryResource.visible_to(onlooker)).to be_empty
      expect(ActivityLog.where(trackable: record, action: "flag.hidden")).to exist
    end

    it "leaves the decision to another admin, since the one who hid it raised it" do
      cast => { community:, admin:, memory: }

      sage = member_in(community, :admin)
      record = Flag.hide_directly!(memory, by: admin, reason: "Shows a home address")

      expect([ admin, sage ].map { |user| record.handled_by?(user) }).to eq([ false, true ])
    end

    it "marks the flag as a direct hide, which a member's own flag never is" do
      cast => { admin:, onlooker:, memory: }

      expect([ Flag.hide_directly!(memory, by: admin, reason: "x"), flag(memory, by: onlooker) ].map(&:hidden_directly?)).to eq([ true, false ])
    end

    it "lets only its flagger make a direct hide's first hide, as it is filed" do
      cast => { community:, admin:, onlooker:, memory: }

      sage = member_in(community, :admin)
      filed = Flag.create!(flaggable: memory, flagger: admin, reason: "x", hidden_directly: true)

      expect { filed.hide_now!(by: onlooker) }.to raise_error(Moderation::Handled::NotTheirsToHandle)
      expect { filed.hide_now!(by: admin) }.to change { filed.reload.hid_at }.from(nil)
      expect(filed.handled_by?(sage)).to be(true)
    end

    it "goes to another admin when there are two from the start, and the operators see nothing of it" do
      cast => { community:, admin:, memory: }

      operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
      sage = member_in(community, :admin)
      record = Flag.hide_directly!(memory, by: admin, reason: "Shows a home address")

      expect(record.handlers).to eq([ sage ])
      expect(Moderation::OperatorQueue.new(operator)).to have_attributes(flags: [], only_admin_hides: [])
    end

    context "in a community with one admin" do
      def an_operator = create(:user).tap { |user| Operatorship.grant!(user: user) }

      it "leaves the decision to that admin, not the operators, who see it in their log" do
        cast => { community:, admin:, memory: }
        operator = an_operator
        record = Flag.hide_directly!(memory, by: admin, reason: "Shows a home address")

        expect(record.handlers).to eq([ admin ])
        expect(Moderation::Queue.new(community, admin)).to have_attributes(flags: [ record ])
        expect(Moderation::OperatorQueue.new(operator)).to have_attributes(flags: [], only_admin_hides: [ record ])
      end

      it "lets them answer it, and keeps the answer in their log and the operators'" do
        cast => { community:, admin:, memory: }
        operator = an_operator

        record = Flag.hide_directly!(memory, by: admin, reason: "Shows a home address")
        record.resolve!("removed", by: admin)

        expect(Moderation::Log.new(community, admin).entries.map(&:action)).to eq(%w[flag.resolved flag.hidden])
        expect(Moderation::OperatorQueue.new(operator).only_admin_hides).to eq([ record ])
        expect(Moderation::OperatorQueue.new(admin).only_admin_hides).to be_empty
      end

      it "goes to the new admin once there are two, as any direct hide does" do
        cast => { community:, admin:, memory: }
        operator = an_operator
        record = Flag.hide_directly!(memory, by: admin, reason: "Shows a home address")
        sage = member_in(community, :admin)

        expect(record.handlers).to eq([ sage ])
        expect(Moderation::OperatorQueue.new(operator)).to have_attributes(flags: [], only_admin_hides: [])
      end

      it "refuses their answer or hide once a second admin arrives after the policy allowed it, checked under the lock" do
        cast => { community:, admin:, memory: }

        record = Flag.hide_directly!(memory, by: admin, reason: "Shows a home address")
        Current.workspace = community
        allowed = FlagPolicy.new(admin, record).resolve?
        member_in(community, :admin)

        expect(allowed).to be(true)
        expect { record.resolve!("kept", by: admin) }.to raise_error(Moderation::Handled::NotTheirsToHandle)
        expect { record.hide_now!(by: admin) }.to raise_error(Moderation::Handled::NotTheirsToHandle)
        expect(record.reload).to have_attributes(open?: true, outcome: nil)
      ensure
        Current.workspace = nil
      end

      it "shows the operators an only admin's hide for 30 days, to the second, open or answered" do
        cast => { community:, admin:, author:, memory: }
        operator = an_operator

        other = create(:memory, workspace: community, author: author, visibility: "community")
        open_hide, answered = freeze_time do
          [ Flag.hide_directly!(memory, by: admin, reason: "Shows a home address"),
            Flag.hide_directly!(other, by: admin, reason: "x").tap { |flag| flag.resolve!("removed", by: admin) } ]
        end
        window = Moderation::Queue::REVEALS_SHOWN_FOR

        shown = [ window - 1.second, window, window + 1.second ].map do |elapsed|
          travel_to(open_hide.created_at + elapsed, with_usec: true) { Moderation::OperatorQueue.new(operator).only_admin_hides.to_set }
        end
        expect(shown.map(&:size)).to eq([ 2, 2, 0 ])
        expect(shown.first).to eq(Set[open_hide, answered])
      end

      it "is only for their own direct hide: a flag they raised as anyone else would still goes to the operators" do
        cast => { admin:, memory: }
        operator = an_operator
        raised = flag(memory, by: admin)

        expect(raised.handlers).to eq([ operator ])
      end

      it "doesn't cover a hide of a reflection on their own anonymous memory, which is still theirs to stay out of" do
        cast => { community:, admin:, author: }
        operator = an_operator
        own = create(:memory, workspace: community, author: admin, visibility: "community", anonymous: true)
        reflection = create(:memory_resource, memory: own, contributor: author)
        record = Flag.hide_directly!(reflection, by: admin, reason: "x")

        expect(record.handlers).to eq([ operator ])
        expect(Moderation::OperatorQueue.new(operator)).to have_attributes(flags: [ record ], only_admin_hides: [])
      end
    end

    it "needs a reason, and changes nothing without one" do
      cast => { admin:, onlooker:, memory: }

      expect { Flag.hide_directly!(memory, by: admin, reason: "") }.to raise_error(ActiveRecord::RecordInvalid)
      expect(MemoryResource.visible_to(onlooker)).to match_array(memory.resources)
    end

    it "leaves no flag behind when the hide's audit row can't be written" do
      cast => { admin:, onlooker:, memory: }

      [ memory, admin, onlooker ]
      allow(ActivityLog).to receive(:create!).and_raise(ActiveRecord::ActiveRecordError)

      expect { Flag.hide_directly!(memory, by: admin, reason: "Shows a home address") }.to raise_error(ActiveRecord::ActiveRecordError)
      expect(Flag.count).to eq(0)
    end
  end

  describe "what it can be about" do
    it "takes its community from what it flags, whatever it was given" do
      cast => { community:, flagger:, memory: }

      expect(Flag.create!(flaggable: memory, flagger: flagger, reason: "x", workspace: create(:workspace)).workspace).to eq(community)
    end

    it "takes only a memory or a resource, and says so without raising" do
      cast => { flagger:, onlooker: }

      record = Flag.new(flaggable_type: "User", flaggable_id: onlooker.id, flagger: flagger, reason: "x")

      expect(record).not_to be_valid
      expect(record.errors.details[:flaggable]).to eq([ { error: :not_visible } ])
    end

    it "answers a memory that doesn't exist exactly as one they can't see, so ids can't be probed" do
      cast => { community:, author:, flagger: }

      unseen = create(:memory, workspace: community, author: author, visibility: "only_me")
      errors = [ unseen.id, Memory.maximum(:id) + 1 ].map do |id|
        Flag.new(flaggable_type: "Memory", flaggable_id: id, flagger: flagger, reason: "x").tap(&:validate).errors.details[:flaggable]
      end

      expect(errors).to all(eq([ { error: :not_visible } ]))
    end
  end

  describe "when what it flagged is gone" do
    it "stays, still knowing whose it was and whether it was anonymous" do
      cast => { author:, flagger:, memory: }

      record = flag(memory, by: flagger)
      memory.destroy!

      expect(record.reload).to have_attributes(flaggable: nil, flagged_author: author, anonymous: false)
    end

    it "can still be resolved" do
      cast => { admin:, flagger:, memory: }

      record = flag(memory, by: flagger)
      memory.destroy!

      expect { record.reload.resolve!("kept", by: admin) }.to change { record.reload.open? }.to(false)
    end
  end

  describe "hiding, once resolved" do
    it "refuses an urgent hide once resolved, even from a copy read before" do
      cast => { admin:, flagger:, onlooker:, memory: }

      record = flag(memory, by: flagger)
      stale = Flag.find(record.id)
      record.resolve!("kept", by: admin)

      expect { stale.hide_now!(by: admin) }.to raise_error(Flag::AlreadyResolved)
      expect(MemoryResource.visible_to(onlooker)).to match_array(memory.resources)
    end

    it "keeps a resource hidden while another open flag still hides it" do
      cast => { community:, admin:, flagger:, onlooker:, memory: }

      first = flag(memory, by: flagger).tap { |f| f.hide_now!(by: admin) }
      flag(memory, by: onlooker).hide_now!(by: admin)

      first.resolve!("kept", by: admin)

      expect(MemoryResource.visible_to(member_in(community))).to be_empty
    end

    it "brings it back once no flag that hid it is still open, and none was answered removed" do
      cast => { admin:, flagger:, onlooker:, memory: }

      first = flag(memory, by: flagger).tap { |f| f.hide_now!(by: admin) }
      second = flag(memory, by: onlooker).tap { |f| f.hide_now!(by: admin) }

      [ first, second ].each { |record| record.resolve!("kept", by: admin) }

      expect(memory.resources.map(&:reload)).to all(have_attributes(hidden?: false))
    end

    it "keeps it hidden for good once a flag that hid it was answered removed" do
      cast => { admin:, flagger:, onlooker:, memory: }

      flag(memory, by: flagger).tap { |f| f.hide_now!(by: admin) }.resolve!("removed", by: admin)
      second = flag(memory, by: onlooker).tap { |f| f.hide_now!(by: admin) }

      second.resolve!("kept", by: admin)

      expect(memory.resources.map(&:reload)).to all(have_attributes(hidden?: true))
    end

    it "rolls an urgent hide back when its audit row can't be written" do
      cast => { admin:, flagger:, memory: }

      record = flag(memory, by: flagger)
      allow(ActivityLog).to receive(:create!).and_raise(ActiveRecord::ActiveRecordError)

      expect { record.hide_now!(by: admin) }.to raise_error(ActiveRecord::ActiveRecordError)
      expect(memory.resources.map(&:reload)).to all(have_attributes(hidden?: false))
    end
  end

  describe "while a whole memory is hidden" do
    def add_to(target, by:) = build(:memory_resource, memory: target, contributor: by)

    it "takes nothing new, no resource and no reflection, while the hide stands" do
      cast => { admin:, flagger:, onlooker:, memory: }

      flag(memory, by: flagger).hide_now!(by: admin)

      expect(add_to(memory.reload, by: onlooker)).not_to be_valid
      expect { add_to(memory, by: onlooker).save! }.to raise_error(ActiveRecord::RecordInvalid, /hidden/i)
    end

    it "still takes nothing once the flag is answered removed" do
      cast => { admin:, flagger:, onlooker:, memory: }

      flag(memory, by: flagger).tap { |f| f.hide_now!(by: admin) }.resolve!("removed", by: admin)

      expect(add_to(memory.reload, by: onlooker)).not_to be_valid
    end

    it "takes new resources again once the flag is answered changed or kept" do
      cast => { admin:, flagger:, onlooker:, memory: }

      flag(memory, by: flagger).tap { |f| f.hide_now!(by: admin) }.resolve!("kept", by: admin)

      expect(add_to(memory.reload, by: onlooker)).to be_valid
    end

    it "isn't held by an open flag that never hid it, or by a hide on one resource" do
      cast => { community:, admin:, flagger:, onlooker:, memory: }

      flag(memory, by: flagger)
      flag(memory.resources.first, by: member_in(community)).hide_now!(by: admin)

      expect(add_to(memory.reload, by: onlooker)).to be_valid
    end
  end
end
