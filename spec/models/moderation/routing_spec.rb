require "rails_helper"

# Who handles items in one community, answered from its admins and their blocks read once: the same answers as
# Moderation.admins_for and .handlers, at the cost of one read however many items it routes.
RSpec.describe Moderation::Routing do
  let(:community) { create(:workspace, max_members: 30) }
  let(:rowan) { create(:membership, :admin, workspace: community).user }
  let(:sage) { create(:membership, :admin, workspace: community).user }
  let(:member) { create(:membership, workspace: community).user }

  it "passes over an admin with a block involved while another is clear, and falls back to them when none is" do
    [ rowan, sage ]
    Block.create!(workspace: community, blocker: member, blocked: rowan)

    expect(described_class.new(community).admins_for(involving: [ member ])).to eq([ sage ])

    Block.create!(workspace: community, blocker: sage, blocked: member)
    expect(described_class.new(community).admins_for(involving: [ member ])).to contain_exactly(rowan, sage)
  end

  it "routes by ids as it routes by people" do
    [ rowan, sage ]
    Block.create!(workspace: community, blocker: member, blocked: rowan)

    expect(described_class.new(community).admins_for(involving: [ member.id ])).to eq([ sage ])
  end

  it "hands an item every admin is part of to the operators, never to an operator who is part of it" do
    rowan
    operator = create(:user).tap { |user| Operatorship.create!(user: user) }
    involved_operator = create(:user).tap { |user| Operatorship.create!(user: user) }

    expect(described_class.new(community).handlers(involving: [ rowan, involved_operator ])).to eq([ operator ])
  end

  it "reads the admins and the blocks once, however many items it routes" do
    [ rowan, sage ]
    people = Array.new(5) { create(:membership, workspace: community).user }
    routing = described_class.new(community)

    reads = count_selects_touching("blocks") { people.each { |person| routing.handlers(involving: [ person ]) } }

    expect(reads).to eq(1)
  end
end
