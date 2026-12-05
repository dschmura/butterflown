require "rails_helper"

RSpec.describe CodeOfConductAcceptance, community_members: true do
  it "records the words agreed to on joining a community: the date they were last revised" do
    user = create(:user)
    community = lakeside

    acceptance = user.accept_code_of_conduct_in!(community)

    expect(acceptance).to have_attributes(workspace: community, version: "2026-11-30")
    expect(CodeOfConduct.version).to eq(User.code_of_conduct_revised_on.iso8601)
  end

  it "leaves the agreement on signing in to the account itself" do
    user = create(:user)
    user.accept_code_of_conduct_in!(lakeside)

    expect(user.reload.code_of_conduct_accepted_at).to be_nil
  end

  it "always names the community it was given in" do
    acceptance = described_class.new(user: create(:user))

    expect(acceptance).not_to be_valid
    expect(acceptance.errors).to be_added(:workspace, :blank)
  end

  it "goes with the account and with the community" do
    user = create(:user)
    community = lakeside
    described_class.create!(user: user, workspace: community)

    expect { community.destroy! }.to change(described_class, :count).by(-1)
    described_class.create!(user: user, workspace: lakeside)
    expect { user.destroy! }.to change(described_class, :count).by(-1)
  end
end
