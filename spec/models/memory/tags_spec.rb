require "rails_helper"

RSpec.describe Memory::Tags, type: :model, community_members: true, taking_part: true do
  def tags(viewer, memory:, **options) = described_class.new(memory, viewer: viewer, **options)

  describe "#targets" do
    it "is the memory, and a reflection only when the page was opened from it" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      reflection = memory.add_reflection(by: cleo, body: "I was there.")

      expect(tags(cleo, memory:).targets).to eq([ memory ])
      expect(tags(cleo, part_id: reflection.id, memory:).targets).to eq([ memory, reflection ])
    end

    it "never takes in a part of another memory, the memory's own words, or a reflection the viewer can't see" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      reflection = memory.add_reflection(by: cleo, body: "I was there.")
      viewer = member_in(community)
      reflection.hide_for!(viewer)

      expect(tags(author, part_id: community_memory(community, author).resources.first.id, memory:).targets).to eq([ memory ])
      expect(tags(author, part_id: memory.resources.first.id, memory:).targets).to eq([ memory ])
      expect(tags(viewer, part_id: reflection.id, memory:).targets).to eq([ memory ])
    end
  end

  describe "#on" do
    it "lists a target's tags by name" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      memory.tag_with("Spring Musical", by: author)
      memory.tag_with("1998", by: author)

      expect(tags(cleo, memory:).on(memory).map { |tagging| tagging.tag.name }).to eq([ "1998", "Spring Musical" ])
    end

    it "keeps a reflection's tags apart from the memory's" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      reflection = memory.add_reflection(by: cleo, body: "I was there.")
      reflection.tag_with("Jones Hall", by: cleo)
      memory.tag_with("1998", by: author)

      page = tags(cleo, part_id: reflection.id, memory:)

      expect(page.on(reflection).map { |tagging| tagging.tag.name }).to eq([ "Jones Hall" ])
      expect(page.on(memory).map { |tagging| tagging.tag.name }).to eq([ "1998" ])
    end
  end

  describe "#choices" do
    it "offers the community's words already on something the viewer can see, by name" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      community_memory(community, author).tag_with("Spring Musical", by: author)
      community_memory(community, author).tag_with("1998", by: author)

      expect(tags(cleo, memory:).choices.map(&:name)).to eq([ "1998", "Spring Musical" ])
    end

    it "puts the words on most memories the viewer can see first, counting none they can't" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      2.times { community_memory(community, author).tag_with("Spring Musical", by: author) }
      community_memory(community, author).tag_with("1998", by: author)
      3.times { community_memory(community, author, visibility: "only_me").tag_with("1998", by: author) }

      expect(tags(cleo, memory:).choices.map(&:name)).to eq([ "Spring Musical", "1998" ])
    end

    it "offers at most #{described_class::CHOICES_LIMIT} words, the most used" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      stub_const("#{described_class}::CHOICES_LIMIT", 2)
      2.times { community_memory(community, author).tag_with("Prom", by: author) }
      2.times { community_memory(community, author).tag_with("Boathouse", by: author) }
      community_memory(community, author).tag_with("Winter Fair", by: author)

      expect(tags(cleo, memory:).choices.map(&:name)).to eq([ "Boathouse", "Prom" ])
    end

    it "keeps back a word that is only on what the viewer can't see, and every other community's words" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      community_memory(community, author, visibility: "only_me").tag_with("Ana's move", by: author)
      elsewhere = create(:workspace, max_members: 20)
      community_memory(elsewhere, member_in(elsewhere)).tag_with("Harbor Day", by: elsewhere.memberships.first.user)

      expect(tags(cleo, memory:).choices).to be_empty
      expect(tags(author, memory:).choices.map(&:name)).to eq([ "Ana's move" ])
    end

    it "offers only this community's words to someone who belongs to another one too" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      elsewhere = create(:workspace, max_members: 20)
      create(:membership, workspace: elsewhere, user: cleo)
      community_memory(elsewhere, member_in(elsewhere)).tag_with("Harbor Day", by: elsewhere.memberships.first.user)

      expect(Tagging.visible_to(cleo).map { |tagging| tagging.tag.name }).to eq([ "Harbor Day" ])
      expect(tags(cleo, memory:).choices).to be_empty
    end

    it "offers a word only on a memory by someone they blocked, since they can still open that memory" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      blocked = member_in(community)
      community_memory(community, blocked).tag_with("Boathouse", by: blocked)
      Block.create!(workspace: community, blocker: cleo, blocked: blocked)

      expect(tags(cleo, memory:).choices.map(&:name)).to eq([ "Boathouse" ])
    end

    it "keeps back a word only on a memory by someone who blocked them everywhere, from another community" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      blocker = member_in(community)
      community_memory(community, blocker).tag_with("Boathouse", by: blocker)
      elsewhere = create(:workspace, max_members: 20)
      [ blocker, cleo ].each { |user| create(:membership, workspace: elsewhere, user: user) }
      block = Block.create!(workspace: elsewhere, blocker: blocker, blocked: cleo)
      expect(tags(cleo, memory:).choices.map(&:name)).to eq([ "Boathouse" ])

      block.update!(everywhere: true)

      expect(described_class.new(memory, viewer: cleo).choices).to be_empty
    end

    it "keeps back a word only on a memory by someone with a block between them" do
      community = lakeside
      author = member_in(community)
      memory = community_memory(community, author)
      cleo = member_in(community, user: create(:user, first_name: "Cleo", last_name: "Park"))

      blocker = member_in(community)
      community_memory(community, blocker).tag_with("Boathouse", by: blocker)
      Block.create!(workspace: community, blocker: blocker, blocked: cleo)

      expect(tags(cleo, memory:).choices).to be_empty
    end
  end
end
