require "rails_helper"

# A community's words as one viewer knows them: only those on something they can see, less memories by people
# they blocked. /docs/developer/tags
RSpec.describe Tag, "in use", type: :model, community_members: true, taking_part: true do
  describe ".known_to" do
    it "is the words on what the viewer can see, on a memory or on a part of it" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      tagged_memory(community, author, "Spring Musical")
      community_memory(community, author).resources.first.tag_with("Boathouse", by: author)
      tagged_memory(community, author, "Ana's move", visibility: "only_me")

      expect(Tag.known_to(viewer, community: community).map(&:name)).to contain_exactly("Spring Musical", "Boathouse")
    end

    it "leaves out a word only on a reflection the viewer hid for themselves" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      memory = community_memory(community, author)
      reflection = memory.resources.create!(kind: "written_reflection", contributor: member_in(community), body: "Me too.")
      reflection.tag_with("Boathouse", by: author)
      reflection.hide_for!(viewer)

      expect(Tag.known_to(viewer, community: community)).to be_empty
    end

    it "knows a word only on memories by someone the viewer blocked, and none of another community's" do
      community = lakeside
      author = member_in(community)
      blocked = member_in(community)
      viewer = member_in(community)
      tagged_memory(community, blocked, "Prom")
      elsewhere = lakeside(name: "Harbor Camp")
      tagged_memory(elsewhere, member_in(elsewhere), "Harbor Day")
      tagged_memory(community, author, "1998")
      Block.create!(workspace: community, blocker: viewer, blocked: blocked)

      expect(Tag.known_to(viewer, community: community).map(&:name)).to contain_exactly("1998", "Prom")
    end

    it "leaves out a word only on memories by someone who blocked the viewer" do
      community = lakeside
      blocker = member_in(community)
      viewer = member_in(community)
      tagged_memory(community, blocker, "Prom")
      Block.create!(workspace: community, blocker: blocker, blocked: viewer)

      expect(Tag.known_to(viewer, community: community)).to be_empty
    end
  end

  describe ".most_used_by" do
    it "puts the words most used on what the viewer sees first, then by name, up to the limit" do
      community = lakeside
      author = member_in(community)
      viewer = member_in(community)
      tagged_memory(community, author, "Winter Fair")
      tagged_memory(community, author, "Boathouse")
      2.times { tagged_memory(community, author, "Prom") }
      3.times { tagged_memory(community, author, "Prom", visibility: "only_me") }

      expect(Tag.most_used_by(viewer, community: community, limit: 2).map(&:name)).to eq([ "Prom", "Boathouse" ])
    end
  end
end
