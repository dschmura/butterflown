require "rails_helper"

RSpec.describe MentionPolicy, :community_members do
  after { Current.workspace = nil }

  def memory(author:, community:, **attrs)
    create(:memory, workspace: community, author: author, visibility: "community", **attrs)
  end

  def new_mention(mentioned_by, on:, person: nil, name: nil)
    Mention.new(memory_resource: on.resources.first, mentioned_by: mentioned_by, mentioned_user: person, typed_name: name)
  end

  describe "#create?" do
    it "lets anyone who can see it mention someone who can too, by default" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user

      viewer = member_in(community)

      expect(described_class.new(viewer, new_mention(viewer, on: memory(author:, community:), person: member_in(community))).create?).to be true
      expect(described_class.new(viewer, new_mention(viewer, on: memory(author:, community:), name: "Coach Ellery")).create?).to be true
    end

    it "lets only the author mention when the author limits mentioning" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user

      limited = memory(tag_rule: "author", author:, community:)
      viewer = member_in(community)

      expect(described_class.new(viewer, new_mention(viewer, on: limited, person: member_in(community))).create?).to be false
      expect(described_class.new(author, new_mention(author, on: limited, person: member_in(community))).create?).to be true
    end

    it "lets only the author widen the audience by mentioning someone who can't see it yet" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user

      named_only = memory(visibility: "specific_people", author:, community:)
      viewer = member_in(community)
      MemoryAccess.create!(memory: named_only, user: viewer)
      outside = member_in(community)

      expect(described_class.new(viewer, new_mention(viewer, on: named_only, person: outside)).create?).to be false
      expect(described_class.new(author, new_mention(author, on: named_only, person: outside)).create?).to be true
    end

    it "refuses someone who can't see the memory, a reader, or a guest" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user

      hidden = memory(visibility: "only_me", author:, community:)
      stranger = member_in(community)

      expect(described_class.new(stranger, new_mention(stranger, on: hidden, name: "x")).create?).to be false
      [ member_in(community, preset: "reader"), member_in(community, :viewer) ].each do |user|
        expect(described_class.new(user, new_mention(user, on: memory(visible_to_guests: true, author:, community:), name: "x")).create?).to be false
      end
    end

    it "refuses a mention on a memory from another community than the one in hand" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user

      viewer = member_in(community)
      mention = new_mention(viewer, on: memory(author:, community:), name: "x")
      elsewhere = create(:workspace)
      create(:membership, workspace: elsewhere, user: viewer)
      Current.workspace = elsewhere

      expect(described_class.new(viewer, mention).create?).to be false
    end

    it "refuses mentioning on someone else's behalf" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user

      viewer = member_in(community)

      expect(described_class.new(viewer, new_mention(author, on: memory(author:, community:), name: "x")).create?).to be false
    end

    it "refuses any mention on an anonymous memory, its author's included" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user

      community.update!(anonymous_posting: true)
      anonymous = memory(anonymous: true, author:, community:)

      expect(described_class.new(author, new_mention(author, on: anonymous, name: "Coach Ellery")).create?).to be false
    end

    it "refuses everyone in an archived community, which is read-only" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user

      shared = memory(author:, community:)
      community.update!(archived_at: Time.current)

      expect(described_class.new(author, new_mention(author, on: shared, name: "Coach Ellery")).create?).to be false
    end
  end

  describe "#update? (approve, remove my name, restore) and #destroy?" do
    it "lets only the mentioned person choose how they appear" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      mentioned_by = member_in(community)
      person = member_in(community)
      mention = memory(author:, community:).resources.first.mention(person: person, by: mentioned_by)

      expect(described_class.new(person, mention).update?).to be true
      [ mentioned_by, author, member_in(community, :admin), nil ].each do |user|
        expect(described_class.new(user, mention).update?).to be false
      end
    end

    it "lets whoever added it and the author delete it, and nobody else" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      mentioned_by = member_in(community)
      person = member_in(community)
      mention = memory(author:, community:).resources.first.mention(person: person, by: mentioned_by)

      [ mentioned_by, author ].each { |user| expect(described_class.new(user, mention).destroy?).to be true }
      [ person, member_in(community), member_in(community, :admin), nil ].each { |user| expect(described_class.new(user, mention).destroy?).to be false }
    end

    it "refuses deleting from outside the memory's community, or once they have left it" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      mentioned_by = member_in(community)
      person = member_in(community)
      mention = memory(author:, community:).resources.first.mention(person: person, by: mentioned_by)

      mention
      Current.workspace = create(:membership, workspace: create(:workspace), user: mentioned_by).workspace
      expect(described_class.new(mentioned_by, mention).destroy?).to be false

      Current.workspace = community
      community.memberships.find_by!(user: mentioned_by).leave!
      expect(described_class.new(mentioned_by, mention).destroy?).to be false
    end

    it "keeps an archived community's mentions as they are, while the person mentioned still answers theirs" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      mentioned_by = member_in(community)
      person = member_in(community)
      mention = memory(author:, community:).resources.first.mention(person: person, by: mentioned_by)

      mention
      community.update!(archived_at: Time.current)

      expect(described_class.new(author, mention).destroy?).to be false
      expect(described_class.new(person, mention).update?).to be true
    end
  end

  describe "someone who hid the memory for themselves" do
    it "can be mentioned as if they hadn't, so nobody learns they hid it" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      hider = member_in(community)
      hidden = memory(author:, community:)
      hidden.hide_for!(hider)

      viewer = member_in(community)

      expect(described_class.new(viewer, new_mention(viewer, on: hidden, person: hider)).create?).to be(true)
    end

    it "can still answer a mention of themselves on it, and finds it among their pending mentions" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = create(:membership, workspace: community).user
      hider = member_in(community)
      hidden = memory(author:, community:)
      hidden.hide_for!(hider)

      mention = hidden.resources.first.mention(by: author, person: hider)

      expect(described_class.new(hider, mention).update?).to be(true)
      someone_elses = hidden.resources.first.mention(by: author, person: member_in(community))
      answered = memory(author:, community:).resources.first.mention(by: author, person: hider).tap(&:approve!) # on another, visible memory

      expect([ someone_elses, answered ].map(&:persisted?)).to eq([ true, true ])
      expect(Mention.awaiting_answer_from(hider)).to eq([ mention ])
      expect(Mention.visible_to(hider)).to eq([ answered ])
    end
  end
end
