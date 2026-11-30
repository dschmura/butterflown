require "rails_helper"

RSpec.describe CodeOfConductAcceptance, community_members: true do
  let(:user) { create(:user) }

  it "records the current version when none is given" do
    acceptance = described_class.create!(user: user)

    expect(acceptance.version).to eq(CodeOfConduct::VERSION)
    expect(acceptance.workspace).to be_nil
  end

  it "answers whether someone has agreed to this version, at sign-up or in a community" do
    community = lakeside

    expect(user.accepted_code_of_conduct?).to be(false)
    described_class.create!(user: user, workspace: community, version: "2025-01-01")
    expect(user.accepted_code_of_conduct?).to be(false)

    user.accept_code_of_conduct!
    expect(user.accepted_code_of_conduct?).to be(true)
  end

  it "goes with the account and with the community" do
    community = lakeside
    described_class.create!(user: user, workspace: community)

    expect { community.destroy! }.to change(described_class, :count).by(-1)
    described_class.create!(user: user)
    expect { user.destroy! }.to change(described_class, :count).by(-1)
  end
end
