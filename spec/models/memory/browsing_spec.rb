require "rails_helper"

RSpec.describe Memory, "browsing by tag and by person", type: :model, community_members: true do
  def memory(visibility = "community", by:, community:)
    create(:memory, workspace: community, author: by, visibility: visibility)
  end

  def browse(tags: [], mentioning: nil, as:) = Memory.browse_for(as, tags: tags, mentioning: mentioning)

  describe "by tag" do
    it "finds memories tagged with it, on the memory or one of its resources" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      musical = create(:tag, workspace: community, name: "Spring Musical")
      create(:tag, workspace: community, name: "1998")

      on_memory = memory(by: author, community:)
      on_memory.tag_with("Spring Musical", by: author)
      on_resource = memory(by: author, community:)
      on_resource.resources.first.tag_with("Spring Musical", by: author)
      memory(by: author, community:)

      expect(browse(tags: [ musical ], as: viewer)).to contain_exactly(on_memory, on_resource)
    end

    it "needs every tag asked for, wherever on the memory each one is" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      musical = create(:tag, workspace: community, name: "Spring Musical")
      year = create(:tag, workspace: community, name: "1998")

      both_on_memory = memory(by: author, community:)
      both_on_memory.tag_with("Spring Musical", by: author)
      both_on_memory.tag_with("1998", by: author)
      split = memory(by: author, community:)
      split.tag_with("Spring Musical", by: author)
      split.resources.first.tag_with("1998", by: author)
      only_one = memory(by: author, community:)
      only_one.tag_with("Spring Musical", by: author)

      expect(browse(tags: [ musical, year ], as: viewer)).to contain_exactly(both_on_memory, split)
    end

    it "finds nothing the viewer couldn't already see: private, shared with others, or narrowed since" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      musical = create(:tag, workspace: community, name: "Spring Musical")
      create(:tag, workspace: community, name: "1998")

      memory("only_me", by: author, community:).tag_with("Spring Musical", by: author)
      named = memory("specific_people", by: author, community:)
      named.accesses.create!(user: member_in(community))
      named.tag_with("Spring Musical", by: author)
      narrowed = memory(by: author, community:)
      narrowed.tag_with("Spring Musical", by: viewer)
      narrowed.update!(visibility: "only_me")

      expect(browse(tags: [ musical ], as: viewer)).to be_empty
    end

    it "doesn't count a tag on a resource the viewer can't see" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      musical = create(:tag, workspace: community, name: "Spring Musical")
      create(:tag, workspace: community, name: "1998")

      tagged = memory(by: author, community:)
      tagged.resources.first.tag_with("Spring Musical", by: author)
      tagged.resources.first.hide_for!(viewer)

      expect(browse(tags: [ musical ], as: viewer)).to be_empty
    end
  end

  describe "by person" do
    def mentioning_cleo(by:, cleo:, author:, community:)
      memory(by: author, community:).tap { |found| found.resources.first.mention(person: cleo, by: by) }
    end

    it "finds memories with an approved mention of them, and not a pending one" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      cleo = member_in(community, mention_setting: "okay")
      create(:tag, workspace: community, name: "Spring Musical")
      create(:tag, workspace: community, name: "1998")

      mentioned = mentioning_cleo(by: author, cleo:, author:, community:)
      waiting = member_in(community)
      memory(by: author, community:).resources.first.mention(person: waiting, by: author)
      memory(by: author, community:)

      expect(browse(mentioning: cleo, as: viewer)).to contain_exactly(mentioned)
      expect(browse(mentioning: waiting, as: viewer)).to be_empty
    end

    it "leaves out a mention whose name was removed, or that lapsed unanswered" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      cleo = member_in(community, mention_setting: "okay")
      create(:tag, workspace: community, name: "Spring Musical")
      create(:tag, workspace: community, name: "1998")

      removed = mentioning_cleo(by: author, cleo:, author:, community:)
      removed.resources.first.mentions.first.unname!
      expect(browse(mentioning: cleo, as: viewer)).to be_empty

      slow = member_in(community)
      memory(by: author, community:).resources.first.mention(person: slow, by: author)
      Mention.lapse_overdue(now: 15.days.from_now)
      expect(browse(mentioning: slow, as: viewer)).to be_empty
    end

    it "leaves out a mention under a block between them and the memory's author, either way" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      cleo = member_in(community, mention_setting: "okay")
      create(:tag, workspace: community, name: "Spring Musical")
      create(:tag, workspace: community, name: "1998")

      mentioning_cleo(by: author, cleo:, author:, community:)
      Block.create!(workspace: community, blocker: cleo, blocked: author)
      expect(browse(mentioning: cleo, as: viewer)).to be_empty

      Block.delete_all
      Block.create!(workspace: community, blocker: author, blocked: cleo)
      expect(browse(mentioning: cleo, as: viewer)).to be_empty
    end

    it "leaves out a mention under a block between them and whoever mentioned them, either way" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      cleo = member_in(community, mention_setting: "okay")
      create(:tag, workspace: community, name: "Spring Musical")
      create(:tag, workspace: community, name: "1998")

      third = member_in(community)
      mentioning_cleo(by: third, cleo:, author:, community:)
      Block.create!(workspace: community, blocker: third, blocked: cleo)
      expect(browse(mentioning: cleo, as: viewer)).to be_empty

      Block.delete_all
      Block.create!(workspace: community, blocker: cleo, blocked: third)
      expect(browse(mentioning: cleo, as: viewer)).to be_empty
    end

    it "doesn't count a mention on a resource the viewer can't see" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      cleo = member_in(community, mention_setting: "okay")
      create(:tag, workspace: community, name: "Spring Musical")
      create(:tag, workspace: community, name: "1998")

      mentioning_cleo(by: author, cleo:, author:, community:).resources.first.hide_for!(viewer)

      expect(browse(mentioning: cleo, as: viewer)).to be_empty
    end

    it "finds nothing across a block between the viewer and that person, either way" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      cleo = member_in(community, mention_setting: "okay")
      create(:tag, workspace: community, name: "Spring Musical")
      create(:tag, workspace: community, name: "1998")

      mentioning_cleo(by: author, cleo:, author:, community:)
      Block.create!(workspace: community, blocker: cleo, blocked: viewer)
      expect(browse(mentioning: cleo, as: viewer)).to be_empty

      Block.delete_all
      Block.create!(workspace: community, blocker: viewer, blocked: cleo)
      expect(browse(mentioning: cleo, as: viewer)).to be_empty
    end

    it "finds nothing the viewer couldn't already see" do
      community = create(:workspace, max_members: 30)
      viewer = member_in(community)
      author = member_in(community)
      cleo = member_in(community, mention_setting: "okay")
      create(:tag, workspace: community, name: "Spring Musical")
      create(:tag, workspace: community, name: "1998")

      memory("specific_people", by: author, community:).resources.first.mention(person: cleo, by: author)

      expect(browse(mentioning: cleo, as: viewer)).to be_empty
    end
  end

  it "combines a tag and a person, the tag on the memory and the person on a resource" do
    community = create(:workspace, max_members: 30)
    viewer = member_in(community)
    author = member_in(community)
    cleo = member_in(community, mention_setting: "okay")
    musical = create(:tag, workspace: community, name: "Spring Musical")
    create(:tag, workspace: community, name: "1998")

    both = memory(by: author, community:)
    both.tag_with("Spring Musical", by: author)
    both.resources.first.mention(person: cleo, by: author)
    memory(by: author, community:).tag_with("Spring Musical", by: author)
    memory(by: author, community:).resources.first.mention(person: cleo, by: author)

    expect(browse(tags: [ musical ], mentioning: cleo, as: viewer)).to contain_exactly(both)
  end

  it "is everything the viewer can see when nothing is asked for" do
    community = create(:workspace, max_members: 30)
    viewer = member_in(community)
    author = member_in(community)
    create(:tag, workspace: community, name: "Spring Musical")
    create(:tag, workspace: community, name: "1998")

    shown = memory(by: author, community:)
    memory("only_me", by: author, community:)

    expect(browse(as: viewer)).to contain_exactly(shown)
  end
end
