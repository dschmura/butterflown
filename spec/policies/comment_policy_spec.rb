require "rails_helper"

RSpec.describe CommentPolicy, :community_members do
  let(:community) { create(:workspace, max_members: 30).tap { |w| Current.workspace = w } }
  let(:author) { community_member }
  let(:shared) { create(:memory, workspace: community, author: author, visibility: "community") }

  after { Current.workspace = nil }

  def comment(by, on: shared) = Comment.new(commentable: on, author: by, body: "Cool memory")

  def allowed?(user, record) = described_class.new(user, record).create?

  describe "#create?" do
    it "lets anyone who can see it comment, by default, on the memory or a reflection" do
      viewer = community_member
      reflection = create(:memory_resource, memory: shared, contributor: community_member)

      expect([ allowed?(viewer, comment(viewer)), allowed?(viewer, comment(viewer, on: reflection)) ]).to all(be(true))
    end

    it "lets only the author comment when the author limits comments" do
      limited = create(:memory, workspace: community, author: author, visibility: "community", comment_rule: "author")
      viewer = community_member

      expect([ allowed?(viewer, comment(viewer, on: limited)), allowed?(author, comment(author, on: limited)) ]).to eq([ false, true ])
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

    it "refuses a memory from another community than the one at hand" do
      viewer = community_member
      elsewhere = create(:workspace)
      create(:membership, workspace: elsewhere, user: viewer)
      theirs = create(:memory, workspace: elsewhere, visibility: "community")

      expect(allowed?(viewer, comment(viewer, on: theirs))).to be(false)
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

    it "refuses both from outside the community, or once they have left it" do
      record
      Current.workspace = create(:membership, workspace: create(:workspace), user: commenter).workspace
      expect(described_class.new(commenter, record)).to have_attributes(update?: false, destroy?: false)

      Current.workspace = community
      community.memberships.find_by!(user: commenter).leave!
      expect(described_class.new(commenter, record)).to have_attributes(update?: false, destroy?: false)
    end
  end
end
