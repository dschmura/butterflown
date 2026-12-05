require "rails_helper"

RSpec.describe CommentPolicy, :community_members do
  let(:community) { create(:workspace, max_members: 30).tap { |w| Current.workspace = w } }
  let(:author) { community_member }
  let(:shared) { create(:memory, workspace: community, author: author, visibility: "community") }

  after { Current.workspace = nil }

  def comment(by, on: shared, **attrs) = Comment.new(commentable: on, author: by, body: "Cool memory", **attrs)

  describe "#create?" do
    it "lets contributors and participants who can see it comment, by default, on the memory or a reflection" do
      reflection = create(:memory_resource, memory: shared, contributor: community_member)

      [ community_member, community_member(preset: "participant"), community_member(:admin) ].each do |user|
        expect([ allowed?(user, comment(user)), allowed?(user, comment(user, on: reflection)) ]).to all(be(true)), user.memberships.first.preset
      end
    end

    it "refuses someone the memory's author blocked, who can't see it" do
      blocked = community_member
      Block.create!(workspace: community, blocker: author, blocked: blocked)

      expect(allowed?(blocked, comment(blocked))).to be(false)
    end

    it "lets only the author comment when the author limits comments, and anyone who can see it otherwise" do
      limited = create(:memory, workspace: community, author: author, visibility: "community", comment_rule: "author")
      viewer = community_member

      expect([ allowed?(viewer, comment(viewer, on: limited)), allowed?(author, comment(author, on: limited)) ]).to eq([ false, true ])
      expect(allowed?(viewer, comment(viewer))).to be(true)
    end

    it "refuses a reader, a guest, someone who can't see it, and commenting in someone else's name" do
      reader = community_member(preset: "reader")
      guest = community_member(:viewer)
      shared.update!(visible_to_guests: true)
      hidden = create(:memory, workspace: community, author: author, visibility: "only_me")
      viewer = community_member

      expect([ allowed?(reader, comment(reader)), allowed?(guest, comment(guest)), allowed?(viewer, comment(viewer, on: hidden)),
               allowed?(viewer, comment(author)) ]).to all(be(false))
    end

    it "refuses commenting on a reflection by someone who blocked them, even on a memory they can see" do
      viewer = community_member
      writer = community_member
      reflection = create(:memory_resource, memory: shared, contributor: writer)
      Block.create!(workspace: community, blocker: writer, blocked: viewer)

      expect(allowed?(viewer, comment(viewer, on: reflection))).to be(false)
      expect(allowed?(viewer, comment(viewer))).to be(true)
    end

    it "refuses while moderation has the whole memory hidden" do
      viewer = community_member
      Flag.create!(flaggable: shared, flagger: community_member, reason: "x").hide_now!(by: community_member(:admin))

      expect(allowed?(viewer, comment(viewer))).to be(false)
    end

    it "refuses a memory from another community than the one at hand, whatever memory it was handed" do
      viewer = community_member
      elsewhere = create(:workspace)
      create(:membership, workspace: elsewhere, user: viewer)
      theirs = create(:memory, workspace: elsewhere, visibility: "community")

      expect(allowed?(viewer, comment(viewer, on: theirs))).to be(false)
      expect(allowed?(viewer, comment(viewer, on: theirs, memory: shared))).to be(false)
    end
  end

  describe "#update? and #destroy?" do
    let(:commenter) { community_member }
    let(:record) { Comment.create!(commentable: shared, author: commenter, body: "Cool memory") }

    it "lets only its writer change it, and its writer or the memory's author take it down" do
      someone = community_member

      expect([ commenter, author, someone ].map { |user| described_class.new(user, record).update? }).to eq([ true, false, false ])
      expect([ commenter, author, someone ].map { |user| described_class.new(user, record).destroy? }).to eq([ true, true, false ])
    end

    it "also lets a reflection's writer take down a comment under their reflection, and only under theirs" do
      writer = community_member
      reflection = create(:memory_resource, memory: shared, contributor: writer)
      under_theirs = Comment.create!(commentable: reflection, author: commenter, body: "Not how it went")
      other_reflection = create(:memory_resource, memory: shared, contributor: community_member)
      under_another = Comment.create!(commentable: other_reflection, author: commenter, body: "Nice")

      expect([ under_theirs, under_another, record ].map { |comment| described_class.new(writer, comment).destroy? }).to eq([ true, false, false ])
      expect(described_class.new(writer, under_theirs).update?).to be(false)
    end

    it "refuses both from outside the community, or once they have left it" do
      record
      Current.workspace = create(:membership, workspace: create(:workspace), user: commenter).workspace
      expect(described_class.new(commenter, record)).to have_attributes(update?: false, destroy?: false)

      Current.workspace = community
      community.memberships.find_by!(user: commenter).leave!
      expect(described_class.new(commenter, record)).to have_attributes(update?: false, destroy?: false)
    end
  end

  it "takes nothing new, and changes or takes down nothing, in a read-only community" do
    commenter = community_member
    record = Comment.create!(commentable: shared, author: commenter, body: "Before.")
    community.update!(archived_at: Time.current)

    expect(allowed?(commenter, comment(commenter))).to be(false)
    expect(described_class.new(commenter, record)).to have_attributes(update?: false, destroy?: false, edit?: false)
    expect(described_class.new(author, record).destroy?).to be(false)
  end

  it "can't change a comment while moderation holds the memory, though its writer can still take it down" do
    commenter = community_member
    record = Comment.create!(commentable: shared, author: commenter, body: "Before.")
    shared.resources.create!(contributor: author, kind: "written_reflection", body: "Words.")
    Flag.hide_directly!(shared, by: community_member(:admin), reason: "harassment")

    expect(described_class.new(commenter, record)).to have_attributes(update?: false, destroy?: true)
  end

  describe "a page that hands over the viewer's membership" do
    it "uses only the viewer's own, in this community" do
      reader = community_member(preset: "reader")
      someone = community_member
      policy = described_class.new(reader, comment(reader))

      policy.known_membership = community.memberships.find_by!(user: someone)

      expect(policy.create?).to be(false)
    end
  end
end
