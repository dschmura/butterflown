require "rails_helper"

RSpec.describe AuthorReveal, type: :model do
  def reveal(memory, by:, through:, reason: "Threats in the text")
    memory.reveal_author_to!(by, reason: reason, through: through)
  end

  it "tells the admin who wrote an anonymous memory, through an open flag on it that reaches them" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    expect(reveal(anonymous, by: admin, through: flag)).to eq(author)
  end

  it "also goes through an open removal request on one of its resources" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

    request = RemovalRequest.create!(memory_resource: anonymous.resources.first, requester: flagger, recipients: "admins", reason: "x")

    expect(reveal(anonymous, through: request, by: admin)).to eq(author)
  end

  it "needs an open item: none, a closed one, or one about another memory won't do" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    other = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    elsewhere = Flag.create!(flaggable: other, flagger: flagger, reason: "x")
    asked_elsewhere = RemovalRequest.create!(memory_resource: other.resources.first, requester: flagger, recipients: "admins", reason: "x")
    closed = flag.tap { |item| item.resolve!("kept", by: admin) }

    [ nil, closed, elsewhere, asked_elsewhere ].each do |item|
      expect { reveal(anonymous, through: item, by: admin) }.to raise_error(ActiveRecord::RecordInvalid)
    end
    expect(AuthorReveal.count).to eq(0)
  end

  it "never goes through an item about someone else's perspective on it, which wasn't about the author" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)

    perspective = create(:memory_resource, memory: anonymous, contributor: flagger)
    item = Flag.create!(flaggable: perspective, flagger: create(:membership, workspace: community).user, reason: "x")

    expect { reveal(anonymous, through: item, by: admin) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(MemoryPolicy.new(admin, anonymous).tap { Current.workspace = community }.reveal_author?).to be(false)
  ensure
    Current.workspace = nil
  end

  it "is refused through an item closed since it was read, under the item's lock" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    stale = Flag.find(flag.id)
    flag.resolve!("kept", by: admin)

    expect { reveal(anonymous, through: stale, by: admin) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(AuthorReveal.count).to eq(0)
  end

  it "is only for an admin the item reaches, not one routed away by a block" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    sage = create(:membership, :admin, workspace: community).user
    Block.create!(workspace: community, blocker: author, blocked: admin)

    expect { reveal(anonymous, by: admin, through: flag) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(reveal(anonymous, by: sage, through: flag)).to eq(author)
  end

  describe "an only admin's own direct hide" do
    it "is theirs to decide, but never an item to reveal through" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
      Operatorship.grant!(user: create(:user))

      own_hide = Flag.hide_directly!(anonymous, by: admin, reason: "Threats in the text")

      expect([ own_hide.open?, own_hide.handled_by?(admin) ]).to eq([ true, true ])
      expect { reveal(anonymous, through: own_hide, by: admin) }.to raise_error(ActiveRecord::RecordInvalid) { |error|
        expect(error.record.errors.details[:moderation_item]).to eq([ { error: :raised_it } ])
      }
      expect(AuthorReveal.count).to eq(0)
    end

    it "leaves a flag someone else raised on the same memory open to a reveal" do
      community = create(:workspace, max_members: 20, anonymous_posting: true)
      admin = create(:membership, :admin, workspace: community).user
      author = create(:membership, workspace: community).user
      flagger = create(:membership, workspace: community).user
      anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
      flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")
      Operatorship.grant!(user: create(:user))

      Flag.hide_directly!(anonymous, by: admin, reason: "Threats in the text")

      expect(flag.handled_by?(admin)).to be(true)
      expect(reveal(anonymous, through: flag, by: admin)).to eq(author)
    end
  end

  it "is still for an admin who hid the memory for themselves" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    anonymous.hide_for!(admin)
    flag
    Current.workspace = community

    expect(MemoryPolicy.new(admin, anonymous).reveal_author?).to be(true)
    expect(reveal(anonymous, by: admin, through: flag)).to eq(author)
  end

  it "is never for the admin who wrote it" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    flagger = create(:membership, workspace: community).user

    create(:membership, :admin, workspace: community)
    theirs = create(:memory, workspace: community, author: admin, visibility: "community", anonymous: true)
    item = Flag.create!(flaggable: theirs, flagger: flagger, reason: "x")

    expect { reveal(theirs, through: item, by: admin) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "logs who revealed it, through which item, and which memory, where only admins read it, without the reason" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    reveal(anonymous, by: admin, through: flag)

    entry = ActivityLog.find_by!(action: "author_reveal.created")
    expect(entry).to have_attributes(visibility: "admin", workspace_id: community.id)
    expect(entry.metadata).to eq("revealed_by" => admin.id, "memory_id" => anonymous.id, "through" => "Flag #{flag.id}")
  end

  it "keeps the reason, encrypted at rest" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    reveal(anonymous, by: admin, through: flag)
    record = AuthorReveal.sole

    expect(record.reason).to eq("Threats in the text")
    raw = AuthorReveal.connection.select_value("SELECT reason FROM author_reveals WHERE id = #{record.id}")
    expect(raw).not_to include("Threats")
  end

  it "needs a reason" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    expect { reveal(anonymous, reason: " ", by: admin, through: flag) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "has nothing to reveal on a memory with its author's name on it" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user

    named = create(:memory, workspace: community, author: author, visibility: "community")
    item = Flag.create!(flaggable: named, flagger: flagger, reason: "x")

    expect { reveal(named, through: item, by: admin) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "takes its community from the memory, whatever it was given" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    record = AuthorReveal.create!(memory: anonymous, revealed_by: admin, reason: "x", moderation_item: flag, workspace: create(:workspace))

    expect(record.workspace).to eq(community)
  end

  it "is made only by an admin of that community who is still here" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    elsewhere = create(:membership, :admin, workspace: create(:workspace)).user
    gone = create(:membership, :admin, workspace: community).tap(&:leave!).user

    [ flagger, elsewhere, gone ].each do |who|
      expect(AuthorReveal.new(memory: anonymous, revealed_by: who, reason: "x", moderation_item: flag)).not_to be_valid
    end
    expect(AuthorReveal.new(memory: anonymous, revealed_by: admin, reason: "x", moderation_item: flag)).to be_valid
  end

  it "says nothing about the author unless its audit row was written" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    flag
    allow(ActivityLog).to receive(:create!).and_raise(ActiveRecord::ActiveRecordError)

    expect { reveal(anonymous, by: admin, through: flag) }.to raise_error(ActiveRecord::ActiveRecordError)
    expect(AuthorReveal.count).to eq(0)
  end

  it "outlives the memory it revealed, still routed by whose it was" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    sage = create(:membership, :admin, workspace: community).user
    reveal(anonymous, by: admin, through: flag)
    Block.create!(workspace: community, blocker: author, blocked: sage)

    anonymous.destroy!

    expect(AuthorReveal.sole).to have_attributes(memory_id: nil, revealed_by: admin, revealed_author: author, involved: [ author ])
    expect(Moderation::Log.new(community, sage).entries.map(&:action)).not_to include("author_reveal.created")
  end

  it "is shown to the other admins it would reach, not to the one who made it" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    sage = create(:membership, :admin, workspace: community).user
    teal = create(:membership, :admin, workspace: community).user
    Block.create!(workspace: community, blocker: author, blocked: teal)
    reveal(anonymous, by: admin, through: flag)

    expect([ admin, sage, teal ].map { |user| Moderation::Queue.new(community, user).reveals.size }).to eq([ 0, 1, 0 ])
  end

  it "stays in the other admins' queues for 30 days, to the second" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    admin = create(:membership, :admin, workspace: community).user
    author = create(:membership, workspace: community).user
    flagger = create(:membership, workspace: community).user
    anonymous = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text")

    sage = create(:membership, :admin, workspace: community).user
    reveal(anonymous, by: admin, through: flag)
    revealed_at = AuthorReveal.sole.created_at
    window = Moderation::Queue::REVEALS_SHOWN_FOR

    shown = [ window - 1.second, window, window + 1.second ].map do |elapsed|
      travel_to(revealed_at + elapsed, with_usec: true) { Moderation::Queue.new(community, sage).reveals.size }
    end
    expect(shown).to eq([ 1, 1, 0 ])
  end
end
