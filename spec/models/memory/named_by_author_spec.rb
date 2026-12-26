require "rails_helper"

RSpec.describe Memory, community_members: true, taking_part: true do
  describe "#named_by_author" do
    it "lists the members the author named, who see it whatever its audience" do
      community = lakeside
      author = member_in(community)
      named = member_in(community)
      memory = community_memory(community, author, visibility: "specific_people", person_ids: [ member_in(community).id ])
      memory.resources.first.mention(by: author, person: named)

      expect(memory.named_by_author).to contain_exactly(named)
      expect(described_class.visible_to(named)).to include(memory)
    end

    it "leaves out typed names, people others named, and anyone the author has since blocked" do
      community = lakeside
      author = member_in(community)
      other = member_in(community)
      blocked = member_in(community)
      memory = community_memory(community, author)
      part = memory.resources.first
      part.mention(by: author, name: "Old Joe")
      part.mention(by: other, person: member_in(community))
      part.mention(by: author, person: blocked)
      Block.create!(workspace: community, blocker: author, blocked: blocked)

      expect(memory.named_by_author).to be_empty
    end

    it "is empty for a memory not saved yet" do
      community = lakeside

      expect(community.draft_memory(by: member_in(community)).named_by_author).to be_empty
    end
  end
end
