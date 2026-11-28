require "rails_helper"

RSpec.describe Tag, type: :model do
  let(:community) { create(:workspace, max_members: 20) }

  it "is one community's word: the same name is one tag there, whatever its case or spacing" do
    first = Tag.named("Spring Musical", community: community)

    expect(Tag.named("  spring   musical ", community: community)).to eq(first)
    expect(first.name).to eq("Spring Musical")
  end

  it "is a different tag in another community" do
    elsewhere = create(:workspace)

    expect(Tag.named("Spring Musical", community: elsewhere)).not_to eq(Tag.named("Spring Musical", community: community))
  end

  it "needs a name of up to 60 characters" do
    expect { Tag.named(" ", community: community) }.to raise_error(ActiveRecord::RecordInvalid)
    expect { Tag.named("x" * 61, community: community) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(Tag.named("x" * 60, community: community)).to be_persisted
  end

  it "holds one name per community in the database too" do
    Tag.named("Jones Hall", community: community)

    expect { Tag.new(workspace: community, name: "jones hall", normalized_name: "jones hall").save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end
end
