require "rails_helper"

RSpec.describe Moderation::OperatorQueue, community_members: true do
  def queue(operator:) = described_class.new(operator)

  it "holds what involves a community's only admin, since no admin there can handle it" do
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    community = create(:workspace, max_members: 30, anonymous_posting: true)
    only_admin = member_in(community, :admin)
    member = member_in(community)

    theirs = create(:memory, workspace: community, author: only_admin, visibility: "community")
    request = RemovalRequest.create!(memory_resource: theirs.resources.first, requester: member, recipients: "admins", reason: "x")
    flag = Flag.create!(flaggable: theirs, flagger: member, reason: "x")
    report = Block.create!(workspace: community, blocker: member, blocked: only_admin).report!(reason: "harassment")

    expect(queue(operator:)).to have_attributes(removal_requests: [ request ], flags: [ flag ], block_reports: [ report ])
    expect([ request, flag, report ].map { |item| item.handled_by?(operator) }).to all(be(true))
  end

  it "holds nothing an admin can handle" do
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    community = create(:workspace, max_members: 30, anonymous_posting: true)
    only_admin = member_in(community, :admin)
    member = member_in(community)

    other = member_in(community)
    Flag.create!(flaggable: create(:memory, workspace: community, author: other, visibility: "community"), flagger: member, reason: "x")
    only_admin

    expect(queue(operator:).flags).to be_empty
  end

  it "shows the block signal about a community's only admin" do
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    community = create(:workspace, max_members: 30, anonymous_posting: true)
    only_admin = member_in(community, :admin)

    only_admin
    Array.new(3) { member_in(community) }
      .each { |blocker| Block.create!(workspace: community, blocker: blocker, blocked: only_admin) }

    expect(queue(operator:).block_signals.sole).to have_attributes(person: only_admin, count: 3, workspace: community)
  end

  it "shows a reveal no other admin of that community was shown" do
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    community = create(:workspace, max_members: 30, anonymous_posting: true)
    only_admin = member_in(community, :admin)
    member = member_in(community)

    anonymous = create(:memory, workspace: community, author: member, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "x")
    anonymous.reveal_author_to!(only_admin, reason: "Threats", through: flag)

    expect(queue(operator:).reveals.map(&:memory)).to eq([ anonymous ])
  end

  it "shows no block signal about someone an admin can hear about" do
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    community = create(:workspace, max_members: 30, anonymous_posting: true)
    only_admin = member_in(community, :admin)
    member = member_in(community)

    only_admin
    Array.new(3) { member_in(community) }
      .each { |blocker| Block.create!(workspace: community, blocker: blocker, blocked: member) }

    expect(queue(operator:).block_signals).to be_empty
  end

  it "shows no reveal another admin of that community was shown" do
    operator = create(:user).tap { |user| Operatorship.grant!(user: user) }
    community = create(:workspace, max_members: 30, anonymous_posting: true)
    only_admin = member_in(community, :admin)
    member = member_in(community)

    create(:membership, :admin, workspace: community)
    anonymous = create(:memory, workspace: community, author: member, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "x")
    anonymous.reveal_author_to!(only_admin, reason: "Threats", through: flag)

    expect(queue(operator:).reveals).to be_empty
  end

  it "is empty for someone who isn't an operator" do
    community = create(:workspace, max_members: 30, anonymous_posting: true)
    only_admin = member_in(community, :admin)
    member = member_in(community)

    theirs = create(:memory, workspace: community, author: only_admin, visibility: "community")
    Flag.create!(flaggable: theirs, flagger: member, reason: "x")
    Array.new(3) { member_in(community) }
      .each { |blocker| Block.create!(workspace: community, blocker: blocker, blocked: only_admin) }
    anonymous = create(:memory, workspace: community, author: member, visibility: "community", anonymous: true)
    anonymous.reveal_author_to!(only_admin, reason: "x", through: Flag.create!(flaggable: anonymous, flagger: member_in(community), reason: "x"))

    expect(described_class.new(member)).to have_attributes(removal_requests: [], flags: [], block_reports: [], block_signals: [], reveals: [])
  end
end
