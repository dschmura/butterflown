require "rails_helper"

RSpec.describe BlockReport, type: :model do
  def report(reason: "harassment", note: "Messages after I asked them to stop", from:)
    from.report!(reason: reason, note: note)
  end

  it "is made from a block, naming who blocked whom" do
    community = create(:workspace, max_members: 20)
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    block = Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    expect(report(from: block)).to have_attributes(workspace: community, reporter: blocker, reported: blocked, reason: "harassment")
  end

  it "takes one of the four reasons" do
    community = create(:workspace, max_members: 20)
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    block = Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    %w[harassment unwanted_contact something_they_posted other].each do |reason|
      BlockReport.delete_all

      expect(report(reason: reason, from: block)).to be_persisted
    end
    expect { report(reason: "spite", from: block) }.to raise_error(ActiveRecord::RecordInvalid)
  end

  it "keeps the note optional, and encrypted at rest" do
    community = create(:workspace, max_members: 20)
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    block = Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    record = report(from: block)

    expect(report(note: nil, from: Block.create!(workspace: community, blocker: blocked, blocked: blocker))).to be_persisted
    raw = BlockReport.connection.select_value("SELECT note FROM block_reports WHERE id = #{record.id}")
    expect(raw).not_to include("asked them")
  end

  it "stays when the block is lifted, since the admins were told" do
    community = create(:workspace, max_members: 20)
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    block = Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    record = report(from: block)

    block.destroy!

    expect(record.reload).to be_persisted
  end

  it "is handled around an admin with a block involving either of them" do
    community = create(:workspace, max_members: 20)
    admin = create(:membership, :admin, workspace: community).user
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    block = Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    sage = create(:membership, :admin, workspace: community).user
    Block.create!(workspace: community, blocker: blocked, blocked: admin)

    expect(report(from: block).handlers).to contain_exactly(sage)
  end

  it "is open once per person at a time, which the database holds to; a closed one makes room for another" do
    community = create(:workspace, max_members: 20)
    admin = create(:membership, :admin, workspace: community).user
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    block = Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    first = report(from: block)
    expect { report(reason: "other", from: block) }.to raise_error(ActiveRecord::RecordNotUnique)

    first.resolve!(by: admin)
    expect { report(reason: "other", from: block) }.to change(described_class, :count).by(1)
  end

  it "resolves once, and logs it where only admins read it" do
    community = create(:workspace, max_members: 20)
    admin = create(:membership, :admin, workspace: community).user
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    block = Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    record = report(from: block)
    record.resolve!(by: admin)

    expect(record.reload).to have_attributes(open?: false, resolved_by: admin)
    expect(ActivityLog.find_by!(action: "block_report.resolved")).to have_attributes(visibility: "admin")
    expect { record.resolve!(by: admin) }.to raise_error(BlockReport::AlreadyResolved)
  end

  it "keeps the block silent until reported: no activity row for blocking" do
    community = create(:workspace, max_members: 20)
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    expect(ActivityLog.where(action: [ "block.created", "block_report.created" ])).to be_empty
  end

  it "needs a block from the reporter to the person reported, in that community" do
    community = create(:workspace, max_members: 20)
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    stranger = create(:membership, workspace: community).user

    [ [ blocked, blocker ], [ blocker, stranger ] ].each do |reporter, reported|
      expect(BlockReport.new(workspace: community, reporter: reporter, reported: reported, reason: "other")).not_to be_valid
    end
  end

  it "accepts a block made in every community they share" do
    community = create(:workspace, max_members: 20)
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    Block.delete_all
    Block.create!(workspace: create(:workspace).tap { |w| [ blocker, blocked ].each { |u| create(:membership, workspace: w, user: u) } },
      blocker: blocker, blocked: blocked, everywhere: true)

    expect(BlockReport.new(workspace: community, reporter: blocker, reported: blocked, reason: "other")).to be_valid
  end

  it "needs both of them to be members of that community still" do
    community = create(:workspace, max_members: 20)
    blocker = create(:membership, workspace: community).user
    blocked = create(:membership, workspace: community).user
    Block.create!(workspace: community, blocker: blocker, blocked: blocked)

    Block.delete_all
    elsewhere = create(:workspace)
    [ blocker, blocked ].each { |user| create(:membership, workspace: elsewhere, user: user) }
    Block.create!(workspace: elsewhere, blocker: blocker, blocked: blocked, everywhere: true)

    [ blocker, blocked ].each do |gone|
      membership = community.memberships.find_by(user: gone).tap(&:leave!)

      expect(BlockReport.new(workspace: community, reporter: blocker, reported: blocked, reason: "other")).not_to be_valid

      membership.reactivate!(self_join: true)
    end
    expect(BlockReport.new(workspace: community, reporter: blocker, reported: blocked, reason: "other")).to be_valid
  end
end
