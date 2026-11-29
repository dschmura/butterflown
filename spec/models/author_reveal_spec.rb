require "rails_helper"

RSpec.describe AuthorReveal, type: :model do
  let(:community) { create(:workspace, max_members: 20, anonymous_posting: true) }
  let(:admin) { create(:membership, :admin, workspace: community).user }
  let(:author) { create(:membership, workspace: community).user }
  let(:flagger) { create(:membership, workspace: community).user }
  let(:anonymous) { create(:memory, workspace: community, author: author, visibility: "community", anonymous: true) }
  let(:flag) { Flag.create!(flaggable: anonymous, flagger: flagger, reason: "Threats in the text") }

  def reveal(memory = anonymous, by: admin, through: flag, reason: "Threats in the text")
    memory.reveal_author_to!(by, reason: reason, through: through)
  end

  it "tells the admin who wrote an anonymous memory, through an open flag on it that reaches them" do
    expect(reveal).to eq(author)
  end

  it "also goes through an open removal request on one of its resources" do
    request = RemovalRequest.create!(memory_resource: anonymous.resources.first, requester: flagger, recipients: "admins", reason: "x")

    expect(reveal(through: request)).to eq(author)
  end

  it "needs an open item: none, a closed one, or one about another memory won't do" do
    other = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    elsewhere = Flag.create!(flaggable: other, flagger: flagger, reason: "x")
    asked_elsewhere = RemovalRequest.create!(memory_resource: other.resources.first, requester: flagger, recipients: "admins", reason: "x")
    closed = flag.tap { |item| item.resolve!("kept", by: admin) }

    [ nil, closed, elsewhere, asked_elsewhere ].each do |item|
      expect { reveal(through: item) }.to raise_error(ActiveRecord::RecordInvalid)
    end
    expect(AuthorReveal.count).to eq(0)
  end

  it "never goes through an item about someone else's perspective on it, which wasn't about the author" do
    perspective = create(:memory_resource, memory: anonymous, contributor: flagger)
    item = Flag.create!(flaggable: perspective, flagger: create(:membership, workspace: community).user, reason: "x")

    expect { reveal(through: item) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(MemoryPolicy.new(admin, anonymous).tap { Current.workspace = community }.reveal_author?).to be(false)
  ensure
    Current.workspace = nil
  end

  it "is refused through an item closed since it was read, under the item's lock" do
    stale = Flag.find(flag.id)
    flag.resolve!("kept", by: admin)

    expect { reveal(through: stale) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(AuthorReveal.count).to eq(0)
  end

  it "is only for an admin the item reaches, not one routed away by a block" do
    sage = create(:membership, :admin, workspace: community).user
    Block.create!(workspace: community, blocker: author, blocked: admin)

    expect { reveal(by: admin) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(reveal(by: sage)).to eq(author)
  end

  describe "an only admin's own direct hide" do
    before { Operatorship.grant!(user: create(:user)) }

    it "is theirs to decide, but never an item to reveal through" do
      own_hide = Flag.hide_directly!(anonymous, by: admin, reason: "Threats in the text")

      expect([ own_hide.open?, own_hide.handled_by?(admin) ]).to eq([ true, true ])
      expect { reveal(through: own_hide) }.to raise_error(ActiveRecord::RecordInvalid) { |error|
        expect(error.record.errors.details[:moderation_item]).to eq([ { error: :raised_it } ])
      }
      expect(AuthorReveal.count).to eq(0)
    end

    it "leaves a flag someone else raised on the same memory open to a reveal" do
      Flag.hide_directly!(anonymous, by: admin, reason: "Threats in the text")

      expect(flag.handled_by?(admin)).to be(true)
      expect(reveal(through: flag)).to eq(author)
    end
  end

  it "is still for an admin who hid the memory for themselves" do
    anonymous.hide_for!(admin)
    flag
    Current.workspace = community

    expect(MemoryPolicy.new(admin, anonymous).reveal_author?).to be(true)
    expect(reveal).to eq(author)
  end

  it "is never for the admin who wrote it" do
    create(:membership, :admin, workspace: community)
    theirs = create(:memory, workspace: community, author: admin, visibility: "community", anonymous: true)
    item = Flag.create!(flaggable: theirs, flagger: flagger, reason: "x")

    expect { reveal(theirs, through: item) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "logs who revealed it, through which item, and which memory, where only admins read it, without the reason" do
    reveal

    entry = ActivityLog.find_by!(action: "author_reveal.created")
    expect(entry).to have_attributes(visibility: "admin", workspace_id: community.id)
    expect(entry.metadata).to eq("revealed_by" => admin.id, "memory_id" => anonymous.id, "through" => "Flag #{flag.id}")
  end

  it "keeps the reason, encrypted at rest" do
    reveal
    record = AuthorReveal.sole

    expect(record.reason).to eq("Threats in the text")
    raw = AuthorReveal.connection.select_value("SELECT reason FROM author_reveals WHERE id = #{record.id}")
    expect(raw).not_to include("Threats")
  end

  it "needs a reason" do
    expect { reveal(reason: " ") }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "has nothing to reveal on a memory with its author's name on it" do
    named = create(:memory, workspace: community, author: author, visibility: "community")
    item = Flag.create!(flaggable: named, flagger: flagger, reason: "x")

    expect { reveal(named, through: item) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "takes its community from the memory, whatever it was given" do
    record = AuthorReveal.create!(memory: anonymous, revealed_by: admin, reason: "x", moderation_item: flag, workspace: create(:workspace))

    expect(record.workspace).to eq(community)
  end

  it "is made only by an admin of that community who is still here" do
    elsewhere = create(:membership, :admin, workspace: create(:workspace)).user
    gone = create(:membership, :admin, workspace: community).tap(&:leave!).user

    [ flagger, elsewhere, gone ].each do |who|
      expect(AuthorReveal.new(memory: anonymous, revealed_by: who, reason: "x", moderation_item: flag)).not_to be_valid
    end
    expect(AuthorReveal.new(memory: anonymous, revealed_by: admin, reason: "x", moderation_item: flag)).to be_valid
  end

  it "says nothing about the author unless its audit row was written" do
    flag
    allow(ActivityLog).to receive(:create!).and_raise(ActiveRecord::ActiveRecordError)

    expect { reveal }.to raise_error(ActiveRecord::ActiveRecordError)
    expect(AuthorReveal.count).to eq(0)
  end

  it "outlives the memory it revealed, still routed by whose it was" do
    sage = create(:membership, :admin, workspace: community).user
    reveal
    Block.create!(workspace: community, blocker: author, blocked: sage)

    anonymous.destroy!

    expect(AuthorReveal.sole).to have_attributes(memory_id: nil, revealed_by: admin, revealed_author: author, involved: [ author ])
    expect(Moderation::Log.new(community, sage).entries.map(&:action)).not_to include("author_reveal.created")
  end

  it "is shown to the other admins it would reach, not to the one who made it" do
    sage = create(:membership, :admin, workspace: community).user
    teal = create(:membership, :admin, workspace: community).user
    Block.create!(workspace: community, blocker: author, blocked: teal)
    reveal

    expect([ admin, sage, teal ].map { |user| Moderation::Queue.new(community, user).reveals.size }).to eq([ 0, 1, 0 ])
  end

  it "stays in the other admins' queues for 30 days, to the second" do
    sage = create(:membership, :admin, workspace: community).user
    reveal
    revealed_at = AuthorReveal.sole.created_at
    window = Moderation::Queue::REVEALS_SHOWN_FOR

    shown = [ window - 1.second, window, window + 1.second ].map do |elapsed|
      travel_to(revealed_at + elapsed, with_usec: true) { Moderation::Queue.new(community, sage).reveals.size }
    end
    expect(shown).to eq([ 1, 1, 0 ])
  end
end
