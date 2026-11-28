require "rails_helper"

RSpec.describe Moderation::OperatorQueue do
  let(:operator) { create(:user).tap { |user| Operatorship.grant!(user: user) } }
  let(:community) { create(:workspace, max_members: 30, anonymous_posting: true) }
  let(:only_admin) { create(:membership, :admin, workspace: community).user }
  let(:member) { create(:membership, workspace: community).user }

  def queue = described_class.new(operator)

  it "holds what involves a community's only admin, since no admin there can handle it" do
    theirs = create(:memory, workspace: community, author: only_admin, visibility: "community")
    request = RemovalRequest.create!(memory_resource: theirs.resources.first, requester: member, recipients: "admins", reason: "x")
    flag = Flag.create!(flaggable: theirs, flagger: member, reason: "x")
    report = Block.create!(workspace: community, blocker: member, blocked: only_admin).report!(reason: "harassment")

    expect(queue).to have_attributes(removal_requests: [ request ], flags: [ flag ], block_reports: [ report ])
    expect([ request, flag, report ].map { |item| item.handled_by?(operator) }).to all(be(true))
  end

  it "holds nothing an admin can handle" do
    other = create(:membership, workspace: community).user
    Flag.create!(flaggable: create(:memory, workspace: community, author: other, visibility: "community"), flagger: member, reason: "x")
    only_admin

    expect(queue.flags).to be_empty
  end

  it "shows the block signal about a community's only admin" do
    only_admin
    Array.new(3) { create(:membership, workspace: community).user }
      .each { |blocker| Block.create!(workspace: community, blocker: blocker, blocked: only_admin) }

    expect(queue.block_signals.sole).to have_attributes(person: only_admin, count: 3, workspace: community)
  end

  it "shows a reveal no other admin of that community was shown" do
    anonymous = create(:memory, workspace: community, author: member, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: create(:membership, workspace: community).user, reason: "x")
    anonymous.reveal_author_to!(only_admin, reason: "Threats", through: flag)

    expect(queue.reveals.map(&:memory)).to eq([ anonymous ])
  end

  it "shows no block signal about someone an admin can hear about" do
    only_admin
    Array.new(3) { create(:membership, workspace: community).user }
      .each { |blocker| Block.create!(workspace: community, blocker: blocker, blocked: member) }

    expect(queue.block_signals).to be_empty
  end

  it "shows no reveal another admin of that community was shown" do
    create(:membership, :admin, workspace: community)
    anonymous = create(:memory, workspace: community, author: member, visibility: "community", anonymous: true)
    flag = Flag.create!(flaggable: anonymous, flagger: create(:membership, workspace: community).user, reason: "x")
    anonymous.reveal_author_to!(only_admin, reason: "Threats", through: flag)

    expect(queue.reveals).to be_empty
  end

  it "is empty for someone who isn't an operator" do
    theirs = create(:memory, workspace: community, author: only_admin, visibility: "community")
    Flag.create!(flaggable: theirs, flagger: member, reason: "x")
    Array.new(3) { create(:membership, workspace: community).user }
      .each { |blocker| Block.create!(workspace: community, blocker: blocker, blocked: only_admin) }
    anonymous = create(:memory, workspace: community, author: member, visibility: "community", anonymous: true)
    anonymous.reveal_author_to!(only_admin, reason: "x", through: Flag.create!(flaggable: anonymous, flagger: create(:membership, workspace: community).user, reason: "x"))

    expect(described_class.new(member)).to have_attributes(removal_requests: [], flags: [], block_reports: [], block_signals: [], reveals: [])
  end
end
