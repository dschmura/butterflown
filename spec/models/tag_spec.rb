require "rails_helper"

RSpec.describe Tag, type: :model do
  describe ".for" do
    it "finds the community's tag by that name, whatever its case or spacing" do
      community = create(:workspace, max_members: 20)

      first = create(:tag, workspace: community, name: "Spring Musical")

      expect(Tag.for("  spring   musical ", community: community)).to eq(first)
    end

    it "builds a new one without saving it, so nothing is planted before a tagging is allowed" do
      community = create(:workspace, max_members: 20)

      built = Tag.for("Spring Musical", community: community)

      expect(built).to be_new_record
      expect(Tag.count).to eq(0)
    end

    it "is a different tag in another community" do
      community = create(:workspace, max_members: 20)

      create(:tag, workspace: community, name: "Spring Musical")

      expect(Tag.for("Spring Musical", community: create(:workspace))).to be_new_record
    end
  end

  describe "normalizing" do
    def normalized(name) = Tag.normalized(name)

    it "folds compatibility forms, non-breaking spaces, and combining accents into one name" do
      expect(normalized("Ｓｐｒｉｎｇ Musical")).to eq(normalized("spring musical"))
      expect(normalized("Café")).to eq(normalized("Café"))
    end

    it "drops zero-width and direction marks, which would make a word that looks the same into another" do
      community = create(:workspace, max_members: 20)

      expect(normalized("​spring­musical‮")).to eq(normalized("springmusical"))
      expect(create(:tag, workspace: community, name: "Jones‍ Hall⁦").name).to eq("Jones Hall")
    end

    it "keeps the name as written, tidied" do
      community = create(:workspace, max_members: 20)

      expect(create(:tag, workspace: community, name: "  Spring  Musical ").name).to eq("Spring Musical")
    end
  end

  it "needs a name of up to 60 characters, counted once tidied" do
    community = create(:workspace, max_members: 20)

    expect(build(:tag, workspace: community, name: " ")).not_to be_valid
    expect(build(:tag, workspace: community, name: "x" * 61)).not_to be_valid
    expect(build(:tag, workspace: community, name: "#{'x' * 60}   ")).to be_valid
  end

  it "holds one name per community in the database too" do
    community = create(:workspace, max_members: 20)

    create(:tag, workspace: community, name: "Jones Hall")

    expect { Tag.new(workspace: community, name: "jones hall", normalized_name: "jones hall").save!(validate: false) }
      .to raise_error(ActiveRecord::RecordNotUnique)
  end
end
