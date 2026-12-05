require "rails_helper"

RSpec.describe AuthorReveal, "by an operator", community_members: true do
  # The community's only admin wrote it, so every admin is part of any item about it and it falls to the operators.

  def reveal(by:, through:, reason: "Threats in the text", anonymous:)
    anonymous.reveal_author_to!(by, reason: reason, through: through)
  end

  it "tells an operator who wrote it, through an open item that fell to them" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "Threats in the text")

    expect(reveal(by: operator, through: flag, anonymous:)).to eq(only_admin)
    expect(AuthorReveal.sole).to have_attributes(revealed_by: operator, by_operator: true)
  end

  it "is refused while an admin of the community can handle the item" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "Threats in the text")

    member_in(community, :admin)

    expect { reveal(by: operator, through: flag, anonymous:) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "is refused to an operator who is part of the item, and goes to another who isn't" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "Threats in the text")

    other = create(:user).tap { |user| Operatorship.grant!(user: user) }
    Operatorship.grant!(user: only_admin)

    expect { reveal(by: only_admin, through: flag, anonymous:) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(reveal(by: other, through: flag, anonymous:)).to eq(only_admin)
  end

  it "is refused to someone who isn't an operator, or no longer is" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "Threats in the text")

    former = create(:user).tap { |user| Operatorship.grant!(user: user).revoke! }
    operator

    [ former, member_in(community) ].each do |who|
      expect { reveal(by: who, through: flag, anonymous:) }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  it "follows the admins' rules: an open item about the memory or the author's own resource, and a reason" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "Threats in the text")

    perspective = create(:memory_resource, memory: anonymous, contributor: member_in(community))
    about_perspective = Flag.create!(flaggable: perspective, flagger: member_in(community), reason: "x")
    closed = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "x").tap { |item| item.resolve!("kept", by: operator) }

    [ about_perspective, closed, nil ].each do |item|
      expect { reveal(through: item, by: operator, anonymous:) }.to raise_error(ActiveRecord::RecordInvalid)
    end
    expect { reveal(reason: " ", by: operator, through: flag, anonymous:) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(AuthorReveal.count).to eq(0)
  end

  it "says nothing about the author unless its audit row was written" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "Threats in the text")

    [ flag, operator ]
    allow(ActivityLog).to receive(:create!).and_raise(ActiveRecord::ActiveRecordError)

    expect { reveal(by: operator, through: flag, anonymous:) }.to raise_error(ActiveRecord::ActiveRecordError)
    expect(AuthorReveal.count).to eq(0)
  end

  it "is shown to the operators, and to no admin, so a sole admin who wrote it is never told" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)

    flagger_admin = member_in(community, :admin)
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
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "Threats in the text")

    Operatorship.grant!(user: only_admin)
    [ flag, operator ]
    reveal(by: operator, through: flag, anonymous:)

    expect(Moderation::OperatorQueue.new(only_admin).reveals).to be_empty
    expect(Moderation::OperatorQueue.new(operator).reveals.size).to eq(1)
  end

  it "is refused through an item closed since it was read, under the item's lock" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "Threats in the text")

    stale = Flag.find(flag.id)
    flag.resolve!("kept", by: operator)

    expect { reveal(through: stale, by: operator, anonymous:) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(AuthorReveal.count).to eq(0)
  end

  it "keeps its audit row out of every community's log, in the operations feed only" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "Threats in the text")

    reveal(by: operator, through: flag, anonymous:)

    entry = ActivityLog.find_by!(action: "author_reveal.created")
    expect(entry.workspace_id).to be_nil
    expect(ActivityLog.for_operations_feed).to include(entry)
    expect(ActivityLog.where(workspace: community)).not_to include(entry)
  end

  it "counts an admin who is also an operator as an admin, shown to the other admins" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    only_admin = member_in(community, :admin)

    sage = member_in(community, :admin)
    author = member_in(community)
    theirs = create(:memory, workspace: community, author: author, visibility: "community", anonymous: true)
    item = Flag.create!(flaggable: theirs, flagger: member_in(community), reason: "x")
    Operatorship.grant!(user: only_admin)

    theirs.reveal_author_to!(only_admin, reason: "x", through: item)

    expect(AuthorReveal.sole.by_operator).to be(false)
    expect(Moderation::Queue.new(community, sage).reveals.size).to eq(1)
  end

  it "lets the policy allow it from outside the community" do
    community = create(:workspace, max_members: 20, anonymous_posting: true)
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    only_admin = member_in(community, :admin)
    anonymous = create(:memory, workspace: community, author: only_admin, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "Threats in the text")

    [ flag, operator ]
    Current.workspace = nil

    expect(MemoryPolicy.new(operator, anonymous).reveal_author?).to be(true)
    expect(MemoryPolicy.new(member_in(community), anonymous).reveal_author?).to be(false)
  end
end
