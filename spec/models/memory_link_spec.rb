require "rails_helper"

RSpec.describe MemoryLink, type: :model, community_members: true, taking_part: true do
  let(:community) { lakeside }
  let(:upstream_author) { member_in(community) }
  let(:writer) { member_in(community) }
  let(:upstream) { community_memory(community, upstream_author, body: "The regatta.") }

  def follow(memory = community_memory(community, writer, body: "What came after."), to: upstream)
    memory.follows_memory_id = to&.id
    memory.save
    memory
  end

  describe "linking" do
    it "lets a member link a memory of theirs to one they can see, and many to one" do
      first = follow
      second = follow(community_memory(community, member_in(community), body: "Another."))

      expect(first.reload.follows_memory_id).to eq(upstream.id)
      expect(second.reload.follows_memory_id).to eq(upstream.id)
      expect(MemoryLink.active.where(upstream: upstream).count).to eq(2)
    end

    it "links a memory to one upstream at most, and changes or clears it on the author's word" do
      memory = follow
      other = community_memory(community, upstream_author, body: "Other.")

      follow(memory, to: other)
      expect(memory.reload.follows_memory_id).to eq(other.id)
      follow(memory, to: nil)
      expect(memory.reload.follows_memory_id).to be_nil
      expect(MemoryLink.where(downstream: memory)).to be_empty
    end

    it "refuses an upstream the author can't see, from another community, itself, or one that follows it" do
      private_one = community_memory(community, upstream_author, visibility: "only_me")
      other_community = lakeside
      elsewhere = community_memory(other_community, member_in(other_community))
      memory = community_memory(community, writer, body: "Mine.")

      [ private_one, elsewhere, memory ].each do |target|
        memory.follows_memory_id = target.id
        expect(memory.save).to be(false)
        expect(memory.errors).to be_added(:follows_memory_id, :not_visible)
      end

      follow(upstream, to: memory)
      memory.follows_memory_id = upstream.id
      expect(memory.save).to be(false)
      expect(memory.errors).to be_added(:follows_memory_id, :circular)
    end

    it "refuses a memory from another community even when the author belongs to both" do
      other_community = lakeside
      create(:membership, workspace: other_community, user: writer)
      there = community_memory(other_community, member_in(other_community))
      memory = community_memory(community, writer)
      memory.follows_memory_id = there.id

      expect(memory.save).to be(false)
      expect(memory.errors).to be_added(:follows_memory_id, :not_visible)
    end

    it "answers the same for an upstream that doesn't exist as for one they can't see" do
      memory = community_memory(community, writer)
      memory.follows_memory_id = Memory.maximum(:id) + 100

      expect(memory.save).to be(false)
      expect(memory.errors).to be_added(:follows_memory_id, :not_visible)
    end
  end

  describe "removing a link" do
    it "lets the upstream author remove it, keeps the downstream, and refuses that pair again" do
      memory = follow
      link = MemoryLink.active.sole

      link.remove!(by: upstream_author)

      expect(memory.reload.follows_memory_id).to be_nil
      expect(Memory.exists?(memory.id)).to be(true)
      memory.follows_memory_id = upstream.id
      expect(memory.save).to be(false)
      expect(memory.errors).to be_added(:follows_memory_id, :removed_by_upstream)
      expect(follow(memory, to: community_memory(community, upstream_author)).reload.follows_memory_id).not_to eq(upstream.id)
    end

    it "lets nobody else remove it" do
      follow
      link = MemoryLink.active.sole

      expect { link.remove!(by: writer) }.to raise_error(MemoryLink::NotTheirs)
      expect(link.reload.removed_at).to be_nil
    end
  end

  describe "reading a link" do
    it "shows each end only to a viewer who can see both" do
      memory = follow
      viewer = member_in(community)
      outsider_to_upstream = member_in(community)
      upstream.update!(visibility: "specific_people", person_ids: [ viewer.id, writer.id ])

      expect(memory.follows_for(viewer)).to eq(upstream)
      expect(upstream.related_for(viewer)).to eq([ memory ])
      expect(memory.follows_for(outsider_to_upstream)).to be_nil
      expect(upstream.related_for(outsider_to_upstream)).to eq([])

      memory.update!(visibility: "only_me")
      expect(memory.follows_for(viewer)).to be_nil
      expect(upstream.related_for(viewer)).to eq([])
    end

    it "lists no memory whose link its upstream author took off" do
      memory = follow
      viewer = member_in(community)
      MemoryLink.active.sole.remove!(by: upstream_author)

      expect(upstream.related_for(viewer)).to eq([])
      expect(memory.follows_for(viewer)).to be_nil
    end

    it "lets the link go when the upstream is deleted and purged, and the downstream stands alone" do
      memory = follow
      upstream.discard!
      expect(memory.follows_for(member_in(community))).to be_nil

      Memory.purge_deleted(now: 91.days.from_now)

      expect(MemoryLink.where(downstream: memory)).to be_empty
      expect(memory.reload).to be_persisted
    end

    it "never folds or names the author of an anonymous end through the link" do
      anonymous = community_memory(community, upstream_author, anonymous: true)
      memory = follow(to: anonymous)

      expect(memory.follows_for(member_in(community)).credit).to be_anonymous
      expect(MemoryLink.column_names).not_to include("author_id", "upstream_author_id", "downstream_author_id")
    end
  end
end
