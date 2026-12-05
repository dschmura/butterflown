require "rails_helper"

RSpec.describe Moderation::Queue do
  def queue_for(admin, community:) = described_class.new(community, admin)

  def blockers_of(person, count, community:)
    Array.new(count) { create(:membership, workspace: community).user }
      .each { |blocker| Block.create!(workspace: community, blocker: blocker, blocked: person) }
  end

  describe "the items" do
    it "holds the open removal requests that reach the admins, flags and block reports" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      member = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      [ rowan, sage ]
      request = RemovalRequest.create!(memory_resource: memory.resources.first, requester: member, recipients: "admins", reason: "x")
      RemovalRequest.create!(memory_resource: memory.resources.first, requester: create(:membership, workspace: community).user, recipients: "author", reason: "x")
      flag = Flag.create!(flaggable: memory, flagger: member, reason: "x")
      report = Block.create!(workspace: community, blocker: member, blocked: author).report!(reason: "other")

      queue = queue_for(rowan, community:)

      expect(queue).to have_attributes(removal_requests: [ request ], flags: [ flag ], block_reports: [ report ])
    end

    it "drops what has been answered" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      member = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      [ rowan, sage ]
      Flag.create!(flaggable: memory, flagger: member, reason: "x").resolve!("kept", by: sage)

      expect(queue_for(rowan, community:).flags).to be_empty
    end

    it "leaves out what another community holds" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      member = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      [ rowan, sage ]
      elsewhere = create(:membership, :admin, workspace: create(:workspace)).user
      Flag.create!(flaggable: memory, flagger: member, reason: "x")

      expect(described_class.new(community, elsewhere).flags).to be_empty
    end

    it "sends an item past an admin with a block involved, to the others" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      member = create(:membership, workspace: community).user
      memory = create(:memory, workspace: community, author: author, visibility: "community")

      [ rowan, sage ]
      Block.create!(workspace: community, blocker: member, blocked: rowan)
      flag = Flag.create!(flaggable: memory, flagger: member, reason: "x")

      expect([ queue_for(rowan, community:).flags, queue_for(sage, community:).flags ]).to eq([ [], [ flag ] ])
    end
  end

  describe "the block signal" do
    it "shows a person blocked by three or more members, with the count and never the names" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user

      [ rowan, sage ]
      blockers_of(author, 3, community:)

      signal = queue_for(rowan, community:).block_signals.sole
      expect(signal).to have_attributes(person: author, count: 3, membership: community.memberships.find_by(user: author))
      expect(signal.to_h.keys).to contain_exactly(:person, :count, :membership)
    end

    it "stays quiet under three" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user

      [ rowan, sage ]
      blockers_of(author, 2, community:)

      expect(queue_for(rowan, community:).block_signals).to be_empty
    end

    it "counts an everywhere block made in another community they share" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user

      [ rowan, sage ]
      blockers_of(author, 2, community:)
      elsewhere = create(:workspace)
      third = create(:membership, workspace: community).user
      [ third, author ].each { |user| create(:membership, workspace: elsewhere, user: user) }
      Block.create!(workspace: elsewhere, blocker: third, blocked: author, everywhere: true)

      expect(queue_for(rowan, community:).block_signals.sole.count).to eq(3)
    end

    it "doesn't count blockers who have left" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user

      [ rowan, sage ]
      blockers = blockers_of(author, 3, community:)
      community.memberships.find_by(user: blockers.first).leave!

      expect(queue_for(rowan, community:).block_signals).to be_empty
    end

    it "is never shown to the admin it is about, only to the others" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user

      [ rowan, sage ]
      blockers_of(rowan, 3, community:)

      expect(queue_for(rowan, community:).block_signals).to be_empty
      expect(queue_for(sage, community:).block_signals.sole.person).to eq(rowan)
    end

    it "isn't shown at all about the only admin; that goes to the operators" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user

      blockers_of(rowan, 3, community:)

      expect(queue_for(rowan, community:).block_signals).to be_empty
    end
  end

  describe "an admin who is part of an item" do
    it "sees a request or flag about what they wrote, as every other admin does, but can't act on it" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      member = create(:membership, workspace: community).user
      anonymous = create(:memory, workspace: community, author: rowan, visibility: "community", anonymous: true)

      sage
      request = RemovalRequest.create!(memory_resource: anonymous.resources.first, requester: member, recipients: "admins", reason: "x")
      flag = Flag.create!(flaggable: anonymous, flagger: author, reason: "x")
      queue = queue_for(rowan, community:)

      expect(queue).to have_attributes(removal_requests: [ request ], flags: [ flag ])
      expect([ request, flag ].map { |item| queue.actionable?(item) }).to all(be(false))
      expect([ request, flag ].map { |item| queue_for(sage, community:).actionable?(item) }).to all(be(true))
    end

    it "isn't told who raised it" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      member = create(:membership, workspace: community).user
      anonymous = create(:memory, workspace: community, author: rowan, visibility: "community", anonymous: true)

      sage
      flag = Flag.create!(flaggable: anonymous, flagger: author, reason: "x")
      request = RemovalRequest.create!(memory_resource: anonymous.resources.first, requester: member, recipients: "admins", reason: "x")

      expect([ rowan, sage, author ].map { |user| flag.raised_by_shown_to?(user) }).to eq([ false, true, true ])
      expect([ rowan, sage, member ].map { |user| request.raised_by_shown_to?(user) }).to eq([ false, true, true ])
    end

    it "doesn't hold a request sent only to them as the author; that one is theirs to answer, not the admins'" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      member = create(:membership, workspace: community).user

      sage
      named = create(:memory, workspace: community, author: rowan, visibility: "community")
      RemovalRequest.create!(memory_resource: named.resources.first, requester: member, recipients: "author", reason: "x")

      expect(queue_for(rowan, community:).removal_requests).to be_empty
    end

    it "never sees a block report about themselves" do
      community = create(:workspace, max_members: 30, anonymous_posting: true)
      rowan = create(:membership, :admin, workspace: community).user
      sage = create(:membership, :admin, workspace: community).user
      member = create(:membership, workspace: community).user

      sage
      report = Block.create!(workspace: community, blocker: member, blocked: rowan).report!(reason: "other")

      expect(queue_for(rowan, community:).block_reports).to be_empty
      expect(queue_for(sage, community:).block_reports).to eq([ report ])
    end
  end

  it "is empty for someone who isn't an admin here, even the author of what was flagged" do
    community = create(:workspace, max_members: 30, anonymous_posting: true)
    rowan = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    member = create(:membership, workspace: community).user
    memory = create(:memory, workspace: community, author: author, visibility: "community")

    Flag.create!(flaggable: memory, flagger: member, reason: "x")
    RemovalRequest.create!(memory_resource: memory.resources.first, requester: member, recipients: "admins", reason: "x")
    rowan

    [ member, author ].each do |user|
      expect(queue_for(user, community:)).to have_attributes(removal_requests: [], flags: [], block_reports: [], block_signals: [])
    end
  end
end
