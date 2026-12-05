require "rails_helper"

RSpec.describe ReflectionPolicy, :community_members do
  let(:community) { create(:workspace, max_members: 30).tap { |w| Current.workspace = w } }
  let(:author) { community_member }
  let(:shared) { create(:memory, workspace: community, author: author, visibility: "community") }

  after { Current.workspace = nil }

  def reflection(by, on: shared) = MemoryResource.new(memory: on, contributor: by, kind: "written_reflection", body: "I was there too")

  it "lets contributors and participants who can see a memory reflect on it, by default" do
    [ community_member, community_member(preset: "participant"), community_member(:admin) ].each do |user|
      expect(allowed?(user, reflection(user))).to be(true)
    end
  end

  it "lets nobody reflect when the author keeps reflections to themselves" do
    limited = create(:memory, workspace: community, author: author, visibility: "community", reflect_rule: "author")
    viewer = community_member

    expect(allowed?(viewer, reflection(viewer, on: limited))).to be(false)
  end

  it "refuses a reader, a guest, someone the author blocked, and reflecting in someone else's name" do
    reader = community_member(preset: "reader")
    guest = community_member(:viewer)
    shared.update!(visible_to_guests: true)
    blocked = community_member
    Block.create!(workspace: community, blocker: author, blocked: blocked)
    viewer = community_member

    expect([ allowed?(reader, reflection(reader)), allowed?(guest, reflection(guest)), allowed?(blocked, reflection(blocked)),
             allowed?(viewer, reflection(author)) ]).to all(be(false))
  end

  it "isn't for the author, whose own words are part of the memory" do
    expect(allowed?(author, reflection(author))).to be(false)
  end

  it "refuses a memory the viewer can't see, or from another community than the one at hand" do
    viewer = community_member
    hidden = create(:memory, workspace: community, author: author, visibility: "only_me")
    elsewhere = create(:workspace)
    create(:membership, workspace: elsewhere, user: viewer)
    theirs = create(:memory, workspace: elsewhere, visibility: "community")

    expect([ allowed?(viewer, reflection(viewer, on: hidden)), allowed?(viewer, reflection(viewer, on: theirs)) ]).to all(be(false))
  end

  describe "#keep_as_memory?" do
    let(:writer) { community_member }
    let(:kept) { shared.add_reflection(by: writer, body: "I was in the pit band") }

    it "lets the writer keep it once the original is deleted, from inside its community" do
      kept
      shared.discard!

      expect(described_class.new(writer, kept).keep_as_memory?).to be(true)
      expect(described_class.new(author, kept).keep_as_memory?).to be(false)
    end

    it "refuses in a community archived or suspended since" do
      kept
      shared.discard!
      community.archive!

      expect(described_class.new(writer, kept).keep_as_memory?).to be(false)
    end

    it "refuses a writer who has left the community" do
      kept
      shared.discard!
      community.memberships.find_by!(user: writer).leave!

      expect(described_class.new(writer, kept).keep_as_memory?).to be(false)
    end

    it "refuses a writer whose role can't post memories, or who is acting from another community" do
      kept
      shared.discard!
      community.memberships.find_by!(user: writer).update!(preset: "reader")
      expect(described_class.new(writer, kept).keep_as_memory?).to be(false)

      community.memberships.find_by!(user: writer).update!(preset: "contributor")
      Current.workspace = create(:membership, workspace: create(:workspace), user: writer).workspace
      expect(described_class.new(writer, kept).keep_as_memory?).to be(false)
    end
  end

  describe "changing or deleting a reflection" do
    it "is its writer's alone, while the community takes changes and the original is in their sight" do
      writer = community_member
      saved = shared.add_reflection(by: writer, body: "Mine.")

      expect(described_class.new(writer, saved)).to have_attributes(update?: true, destroy?: true)
      expect(described_class.new(community_member, saved)).to have_attributes(update?: false, destroy?: false)
      expect(described_class.new(author, saved)).to have_attributes(update?: false, destroy?: false)

      shared.update!(visibility: "only_me")
      expect(described_class.new(writer, saved)).to have_attributes(update?: false, destroy?: true)

      shared.update!(visibility: "community")
      community.update!(archived_at: Time.current)
      expect(described_class.new(writer, saved)).to have_attributes(update?: false, destroy?: false)
    end
  end
end
