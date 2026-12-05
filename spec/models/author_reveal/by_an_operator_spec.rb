require "rails_helper"

RSpec.describe AuthorReveal, "by an operator", community_members: true do
  let(:community) { create(:workspace, max_members: 20, anonymous_posting: true) }
  let(:operator) { create(:user).tap { |user| Operatorship.grant!(user: user) } }
  # The community's only admin wrote it, so every admin is part of any item about it and it falls to the operators.
  let(:only_admin) { community_member(:admin) }
  let(:anonymous) { create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true) }
  let(:flag) { Flag.create!(flaggable: anonymous, flagger: community_member, reason: "Threats in the text") }

  def reveal(by: operator, through: flag, reason: "Threats in the text")
    anonymous.reveal_author_to!(by, reason: reason, through: through)
  end

  it "tells an operator who wrote it, through an open item that fell to them" do
    expect(reveal).to eq(only_admin)
    expect(AuthorReveal.sole).to have_attributes(revealed_by: operator, by_operator: true)
  end

  it "is refused while an admin of the community can handle the item" do
    community_member(:admin)

    expect { reveal }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "is refused to an operator who is part of the item, and goes to another who isn't" do
    other = create(:user).tap { |user| Operatorship.grant!(user: user) }
    Operatorship.grant!(user: only_admin)

    expect { reveal(by: only_admin) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(reveal(by: other)).to eq(only_admin)
  end

  it "is refused to someone who isn't an operator, or no longer is" do
    former = create(:user).tap { |user| Operatorship.grant!(user: user).revoke! }
    operator

    [ former, community_member ].each do |who|
      expect { reveal(by: who) }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  it "follows the admins' rules: an open item about the memory or the author's own resource, and a reason" do
    perspective = create(:memory_resource, memory: anonymous, contributor: community_member)
    about_perspective = Flag.create!(flaggable: perspective, flagger: community_member, reason: "x")
    closed = Flag.create!(flaggable: anonymous, flagger: community_member, reason: "x").tap { |item| item.resolve!("kept", by: operator) }

    [ about_perspective, closed, nil ].each do |item|
      expect { reveal(through: item) }.to raise_error(ActiveRecord::RecordInvalid)
    end
    expect { reveal(reason: " ") }.to raise_error(ActiveRecord::RecordInvalid)
    expect(AuthorReveal.count).to eq(0)
  end

  it "says nothing about the author unless its audit row was written" do
    [ flag, operator ]
    allow(ActivityLog).to receive(:create!).and_raise(ActiveRecord::ActiveRecordError)

    expect { reveal }.to raise_error(ActiveRecord::ActiveRecordError)
    expect(AuthorReveal.count).to eq(0)
  end

  it "is shown to the operators, and to no admin, so a sole admin who wrote it is never told" do
    flagger_admin = community_member(:admin)
    item = Flag.create!(flaggable: anonymous, flagger: flagger_admin, reason: "x")
    other = create(:user).tap { |user| Operatorship.grant!(user: user) }
    anonymous.reveal_author_to!(operator, reason: "Threats", through: item)

    expect([ operator, other ].map { |user| Moderation::OperatorQueue.new(user).reveals.size }).to eq([ 1, 1 ])
    [ only_admin, flagger_admin ].each do |admin|
      expect(Moderation::Queue.new(community, admin).reveals).to be_empty
      expect(Moderation::Log.new(community, admin).entries.map(&:action)).not_to include("author_reveal.created")
    end
  end

  it "is never shown to an operator it is about, as a sole admin who is also an operator" do
    Operatorship.grant!(user: only_admin)
    [ flag, operator ]
    reveal

    expect(Moderation::OperatorQueue.new(only_admin).reveals).to be_empty
    expect(Moderation::OperatorQueue.new(operator).reveals.size).to eq(1)
  end

  it "is refused through an item closed since it was read, under the item's lock" do
    stale = Flag.find(flag.id)
    flag.resolve!("kept", by: operator)

    expect { reveal(through: stale) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(AuthorReveal.count).to eq(0)
  end

  it "keeps its audit row out of every community's log, in the operations feed only" do
    reveal

    entry = ActivityLog.find_by!(action: "author_reveal.created")
    expect(entry.workspace_id).to be_nil
    expect(ActivityLog.for_operations_feed).to include(entry)
    expect(ActivityLog.where(workspace: community)).not_to include(entry)
  end

  it "counts an admin who is also an operator as an admin, shown to the other admins" do
    sage = community_member(:admin)
    author = community_member
    theirs = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    item = Flag.create!(flaggable: theirs, flagger: community_member, reason: "x")
    Operatorship.grant!(user: only_admin)

    theirs.reveal_author_to!(only_admin, reason: "x", through: item)

    expect(AuthorReveal.sole.by_operator).to be(false)
    expect(Moderation::Queue.new(community, sage).reveals.size).to eq(1)
  end

  it "lets the policy allow it from outside the community" do
    [ flag, operator ]
    Current.workspace = nil

    expect(MemoryPolicy.new(operator, anonymous).reveal_author?).to be(true)
    expect(MemoryPolicy.new(community_member, anonymous).reveal_author?).to be(false)
  end
end
