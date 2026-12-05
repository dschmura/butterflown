require "rails_helper"

RSpec.describe TaggingPolicy, :community_members do
  after { Current.workspace = nil }

  def tagging(by, on:, community:)
    Tagging.new(tag: Tag.for("Spring Musical", community: community), taggable: on, added_by: by)
  end

  describe "#create?" do
    it "lets anyone who can see it tag a memory or a resource, by default" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = member_in(community)
      shared = create(:memory, workspace: community, author: author, visibility: "community")

      viewer = member_in(community)

      expect(described_class.new(viewer, tagging(viewer, on: shared, community:)).create?).to be(true)
      expect(described_class.new(viewer, tagging(viewer, on: shared.resources.first, community:)).create?).to be(true)
    end

    it "lets only the author tag when the author limits tagging, as with mentions" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = member_in(community)

      limited = create(:memory, workspace: community, author: author, visibility: "community", tag_rule: "author")
      viewer = member_in(community)

      expect(described_class.new(viewer, tagging(viewer, on: limited, community:)).create?).to be(false)
      expect(described_class.new(author, tagging(author, on: limited, community:)).create?).to be(true)
    end

    it "refuses someone who can't see it, a preset that can't tag, or tagging in someone else's name" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = member_in(community)
      shared = create(:memory, workspace: community, author: author, visibility: "community")

      hidden = create(:memory, workspace: community, author: author, visibility: "only_me")
      reader = member_in(community, preset: "reader")
      viewer = member_in(community)

      expect(described_class.new(viewer, tagging(viewer, on: hidden, community:)).create?).to be(false)
      expect(described_class.new(reader, tagging(reader, on: shared, community:)).create?).to be(false)
      expect(described_class.new(viewer, tagging(author, on: shared, community:)).create?).to be(false)
    end

    it "refuses a memory from another community than the one at hand" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }

      elsewhere = create(:workspace)
      viewer = member_in(community)
      create(:membership, workspace: elsewhere, user: viewer)
      theirs = create(:memory, workspace: elsewhere, visibility: "community")

      expect(described_class.new(viewer, Tagging.new(tag: Tag.for("x", community: elsewhere), taggable: theirs, added_by: viewer)).create?)
        .to be(false)
    end
  end

  describe "#destroy?" do
    it "lets whoever added it, or the memory's author, take it off" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = member_in(community)
      shared = create(:memory, workspace: community, author: author, visibility: "community")

      viewer = member_in(community)
      record = shared.tag_with("Spring Musical", by: viewer)

      expect([ viewer, author, member_in(community) ].map { |user| described_class.new(user, record).destroy? }).to eq([ true, true, false ])
    end

    it "keeps an archived community's tags as they are, and adds none" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = member_in(community)
      shared = create(:memory, workspace: community, author: author, visibility: "community")

      record = shared.tag_with("Spring Musical", by: author)
      community.update!(archived_at: Time.current)

      expect(described_class.new(author, record).destroy?).to be(false)
      expect(described_class.new(author, tagging(author, on: shared, community:)).create?).to be(false)
    end

    it "refuses them from outside the memory's community, or once they have left it" do
      community = create(:workspace, max_members: 20).tap { |w| Current.workspace = w }
      author = member_in(community)
      shared = create(:memory, workspace: community, author: author, visibility: "community")

      viewer = member_in(community)
      record = shared.tag_with("Spring Musical", by: viewer)

      Current.workspace = create(:membership, workspace: create(:workspace), user: viewer).workspace
      expect(described_class.new(viewer, record).destroy?).to be(false)

      Current.workspace = community
      community.memberships.find_by!(user: viewer).leave!
      expect(described_class.new(viewer, record).destroy?).to be(false)
    end
  end
end
