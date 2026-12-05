require "rails_helper"

RSpec.describe BlockReportPolicy do
  after { Current.workspace = nil }

  it "lets only the blocker report their block" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    block = Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    expect(described_class.new(blocker, block).report?).to be(true)
    expect(described_class.new(blocked, block).report?).to be(false)
  end

  it "lets a current member here send a report only as themselves" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user

    report = BlockReport.new(workspace: community, reporter: blocker, reported: blocked)
    other_community = BlockReport.new(workspace: create(:workspace), reporter: blocker, reported: blocked)

    expect(described_class.new(blocker, report).create?).to be(true)
    expect(described_class.new(blocked, report).create?).to be(false)
    expect(described_class.new(blocker, other_community).create?).to be(false)
    membership = community.memberships.find_by!(user: blocker)
    membership.leave!
    expect(described_class.new(blocker, report).create?).to be(false)
  end

  it "lets only a handling admin resolve a report" do
    community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
    admin = create(:membership, :admin, workspace: community).user
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    block = Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    report = block.report!(reason: "other")

    expect([ admin, blocker ].map { |user| described_class.new(user, report).resolve? }).to eq([ true, false ])
  end
end
