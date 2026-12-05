require "rails_helper"

RSpec.describe Memory, "browsing by tag and by person", type: :model, community_members: true do
  let(:community) { create(:workspace, max_members: 30) }
  let(:viewer) { community_member }
  let(:author) { community_member }
  let(:cleo) { community_member(mention_setting: "okay") }
  let!(:musical) { create(:tag, workspace: community, name: "Spring Musical") }
  let!(:year) { create(:tag, workspace: community, name: "1998") }

  def memory(visibility = "community", by: author)
    create(:memory, workspace: community, author: by, visibility: visibility)
  end

  def browse(tags: [], mentioning: nil, as: viewer) = Memory.browse_for(as, tags: tags, mentioning: mentioning)

  describe "by tag" do
    it "finds memories tagged with it, on the memory or one of its resources" do
      on_memory = memory
      on_memory.tag_with("Spring Musical", by: author)
      on_resource = memory
      on_resource.resources.first.tag_with("Spring Musical", by: author)
      memory

      expect(browse(tags: [ musical ])).to contain_exactly(on_memory, on_resource)
    end

    it "needs every tag asked for, wherever on the memory each one is" do
      both_on_memory = memory
      both_on_memory.tag_with("Spring Musical", by: author)
      both_on_memory.tag_with("1998", by: author)
      split = memory
      split.tag_with("Spring Musical", by: author)
      split.resources.first.tag_with("1998", by: author)
      only_one = memory
      only_one.tag_with("Spring Musical", by: author)

      expect(browse(tags: [ musical, year ])).to contain_exactly(both_on_memory, split)
    end

    it "finds nothing the viewer couldn't already see: private, shared with others, or narrowed since" do
      memory("only_me").tag_with("Spring Musical", by: author)
      named = memory("specific_people")
      named.accesses.create!(user: community_member)
      named.tag_with("Spring Musical", by: author)
      narrowed = memory
      narrowed.tag_with("Spring Musical", by: viewer)
      narrowed.update!(visibility: "only_me")

      expect(browse(tags: [ musical ])).to be_empty
    end

    it "doesn't count a tag on a resource the viewer can't see" do
      tagged = memory
      tagged.resources.first.tag_with("Spring Musical", by: author)
      tagged.resources.first.hide_for!(viewer)

      expect(browse(tags: [ musical ])).to be_empty
    end
  end

  describe "by person" do
    def mentioning_cleo(by: author)
      memory.tap { |found| found.resources.first.mention(person: cleo, by: by) }
    end

    it "finds memories with an approved mention of them, and not a pending one" do
      mentioned = mentioning_cleo
      waiting = community_member
      memory.resources.first.mention(person: waiting, by: author)
      memory

      expect(browse(mentioning: cleo)).to contain_exactly(mentioned)
      expect(browse(mentioning: waiting)).to be_empty
    end

    it "leaves out a mention whose name was removed, or that lapsed unanswered" do
      removed = mentioning_cleo
      removed.resources.first.mentions.first.unname!
      expect(browse(mentioning: cleo)).to be_empty

      slow = community_member
      memory.resources.first.mention(person: slow, by: author)
      Mention.lapse_overdue(now: 15.days.from_now)
      expect(browse(mentioning: slow)).to be_empty
    end

    it "leaves out a mention under a block between them and the memory's author, either way" do
      mentioning_cleo
      Block.create!(workspace: community, blocker: cleo, blocked: author)
      expect(browse(mentioning: cleo)).to be_empty

      Block.delete_all
      Block.create!(workspace: community, blocker: author, blocked: cleo)
      expect(browse(mentioning: cleo)).to be_empty
    end

    it "leaves out a mention under a block between them and whoever mentioned them, either way" do
      third = community_member
      mentioning_cleo(by: third)
      Block.create!(workspace: community, blocker: third, blocked: cleo)
      expect(browse(mentioning: cleo)).to be_empty

      Block.delete_all
      Block.create!(workspace: community, blocker: cleo, blocked: third)
      expect(browse(mentioning: cleo)).to be_empty
    end

    it "doesn't count a mention on a resource the viewer can't see" do
      mentioning_cleo.resources.first.hide_for!(viewer)

      expect(browse(mentioning: cleo)).to be_empty
    end

    it "finds nothing across a block between the viewer and that person, either way" do
      mentioning_cleo
      Block.create!(workspace: community, blocker: cleo, blocked: viewer)
      expect(browse(mentioning: cleo)).to be_empty

      Block.delete_all
      Block.create!(workspace: community, blocker: viewer, blocked: cleo)
      expect(browse(mentioning: cleo)).to be_empty
    end

    it "finds nothing the viewer couldn't already see" do
      memory("specific_people").resources.first.mention(person: cleo, by: author)

      expect(browse(mentioning: cleo)).to be_empty
    end
  end

  it "combines a tag and a person, the tag on the memory and the person on a resource" do
    both = memory
    both.tag_with("Spring Musical", by: author)
    both.resources.first.mention(person: cleo, by: author)
    memory.tag_with("Spring Musical", by: author)
    memory.resources.first.mention(person: cleo, by: author)

    expect(browse(tags: [ musical ], mentioning: cleo)).to contain_exactly(both)
  end

  it "is everything the viewer can see when nothing is asked for" do
    shown = memory
    memory("only_me")

    expect(browse).to contain_exactly(shown)
  end
end
