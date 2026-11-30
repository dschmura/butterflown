require "rails_helper"

RSpec.describe JoiningGate, community_members: true do
  it "fails loudly without a community, so a controller that reaches it without one is never waved through" do
    expect { described_class.unfinished?(nil, create(:user)) }.to raise_error(ArgumentError)
  end

  it "answers for one member: still joining, finished, or not a member at all" do
    community = lakeside
    member = create(:user)
    membership = create(:membership, workspace: community, user: member, joining_step: "mentions")

    expect(described_class.unfinished?(community, member)).to be(true)
    membership.update!(joining_step: nil)
    expect(described_class.unfinished?(community, member)).to be(false)
    expect(described_class.unfinished?(community, create(:user))).to be(false)
  end
end
