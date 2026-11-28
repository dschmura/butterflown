require "rails_helper"

RSpec.describe Moderation::Log do
  let(:community) { create(:workspace, max_members: 30, anonymous_posting: true) }
  let(:rowan) { create(:membership, :admin, workspace: community).user }
  let(:sage) { create(:membership, :admin, workspace: community).user }
  let(:author) { create(:membership, workspace: community).user }
  let(:member) { create(:membership, workspace: community).user }
  let(:memory) { create(:memory, workspace: community, author: author, visibility: "community") }

  def entries_for(admin) = described_class.new(community, admin).entries

  it "holds what admins did about moderation items here, newest first" do
    flag = Flag.create!(flaggable: memory, flagger: member, reason: "x")
    flag.hide_now!(by: rowan)
    travel(1.minute) { flag.resolve!("removed", by: rowan) }

    expect(entries_for(sage).map(&:action)).to eq(%w[flag.resolved flag.hidden])
  end

  it "routes each row like its item: never to an admin the queue sends it past" do
    [ rowan, sage ]
    Block.create!(workspace: community, blocker: member, blocked: rowan)
    Flag.create!(flaggable: memory, flagger: member, reason: "x").resolve!("kept", by: sage)

    expect([ entries_for(rowan), entries_for(sage) ].map(&:size)).to eq([ 0, 1 ])
  end

  it "never shows an admin the reveal of their own anonymous memory" do
    writer = create(:membership, :admin, workspace: community).user
    anonymous = create(:memory, workspace: community, author: writer, visibility: "community", anonymous: true)
    anonymous.reveal_author_to!(sage, reason: "x", through: Flag.create!(flaggable: anonymous, flagger: member, reason: "x"))

    expect([ entries_for(writer), entries_for(rowan) ].map(&:size)).to eq([ 0, 1 ])
  end

  it "leaves out another community's rows" do
    elsewhere = create(:workspace)
    [ member, author ].each { |user| create(:membership, workspace: elsewhere, user: user) }
    there = create(:membership, :admin, workspace: elsewhere).user
    Flag.create!(flaggable: create(:memory, workspace: elsewhere, author: author, visibility: "community"), flagger: member, reason: "x")
      .resolve!("kept", by: there)

    expect(entries_for(rowan)).to be_empty
  end

  it "keeps what was decided about a removal request after its resource is gone" do
    request = RemovalRequest.create!(memory_resource: memory.resources.first, requester: member, recipients: "admins", reason: "x")
    request.decide!("removed", by: rowan)
    memory.destroy!

    expect(entries_for(sage).map(&:action)).to eq(%w[removal_request.decided])
  end
end
