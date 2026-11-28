require "rails_helper"

RSpec.describe Memory, "browsing by tag and by person", type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 30) }
  let(:viewer) { community_member }
  let(:author) { community_member }
  let(:cleo) { community_member(mention_setting: "okay") }
  let(:musical) { Tag.named("Spring Musical", community: community) }

  def memory(visibility = "community", by: author)
    create(:memory, workspace: community, author: by, visibility: visibility)
  end

  def browse(tags: [], mentioning: nil, as: viewer) = Memory.browse_for(as, tags: tags, mentioning: mentioning)

  describe "by tag" do
    it "finds memories tagged with it, on the memory or one of its resources" do
      on_memory = memory.tap { |m| m.tag_with("Spring Musical", by: author) }
      on_resource = memory.tap { |m| m.resources.first.tag_with("Spring Musical", by: author) }
      memory

      expect(browse(tags: [ musical ])).to contain_exactly(on_memory, on_resource)
    end

    it "needs every tag asked for" do
      both = memory.tap { |m| m.tag_with("Spring Musical", by: author) && m.tag_with("1998", by: author) }
      memory.tap { |m| m.tag_with("Spring Musical", by: author) }

      expect(browse(tags: [ musical, Tag.named("1998", community: community) ])).to contain_exactly(both)
    end

    it "finds nothing the viewer couldn't already see" do
      memory("only_me").tag_with("Spring Musical", by: author)

      expect(browse(tags: [ musical ])).to be_empty
    end

    it "doesn't count a tag on a resource the viewer can't see" do
      tagged = memory.tap { |m| m.resources.first.tag_with("Spring Musical", by: author) }
      tagged.resources.first.hide_for!(viewer)

      expect(browse(tags: [ musical ])).to be_empty
    end
  end

  describe "by person" do
    it "finds memories with an approved mention of them" do
      mentioned = memory.tap { |m| m.resources.first.mention(person: cleo, by: author) }
      pending = memory.tap { |m| m.resources.first.mention(person: community_member, by: author) }
      memory

      expect(browse(mentioning: cleo)).to contain_exactly(mentioned)
      expect(browse(mentioning: pending.resources.first.mentions.first.mentioned_user)).to be_empty
    end

    it "leaves out a mention that reads as unnamed, under a block with the author or whoever mentioned them" do
      by_author = memory.tap { |m| m.resources.first.mention(person: cleo, by: author) }
      Block.create!(workspace: community, blocker: cleo, blocked: author)

      expect(browse(mentioning: cleo)).not_to include(by_author)
    end

    it "doesn't count a mention on a resource the viewer can't see" do
      mentioned = memory.tap { |m| m.resources.first.mention(person: cleo, by: author) }
      mentioned.resources.first.hide_for!(viewer)

      expect(browse(mentioning: cleo)).to be_empty
    end

    it "leaves out a mention made by someone they have a block with" do
      third = community_member
      memory.resources.first.mention(person: cleo, by: third)
      Block.create!(workspace: community, blocker: third, blocked: cleo)

      expect(browse(mentioning: cleo)).to be_empty
    end

    it "finds nothing across a block between the viewer and that person, either way" do
      memory.resources.first.mention(person: cleo, by: author)
      Block.create!(workspace: community, blocker: cleo, blocked: viewer)
      expect(browse(mentioning: cleo)).to be_empty

      Block.delete_all
      Block.create!(workspace: community, blocker: viewer, blocked: cleo)
      expect(browse(mentioning: cleo)).to be_empty
    end

    it "finds nothing the viewer couldn't already see" do
      memory("only_me").resources.first.mention(name: "x", by: author)
      memory("specific_people").resources.first.mention(person: cleo, by: author)

      expect(browse(mentioning: cleo)).to be_empty
    end
  end

  it "combines a tag and a person" do
    both = memory.tap { |m| m.tag_with("Spring Musical", by: author) && m.resources.first.mention(person: cleo, by: author) }
    memory.tap { |m| m.tag_with("Spring Musical", by: author) }
    memory.tap { |m| m.resources.first.mention(person: cleo, by: author) }

    expect(browse(tags: [ musical ], mentioning: cleo)).to contain_exactly(both)
  end

  it "is everything the viewer can see when nothing is asked for" do
    shown = memory
    memory("only_me")

    expect(browse).to contain_exactly(shown)
  end
end
