require "rails_helper"

RSpec.describe MemoryLink, type: :model, community_members: true, taking_part: true do
  def follow(memory, to:)
    memory.follows_memory_id = to&.id
    memory.save
    memory
  end

  describe "linking" do
    it "lets a member link a memory of theirs to one they can see, and many to one" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      first = follow(community_memory(community, writer, body: "What came after."), to: upstream)
      second = follow(community_memory(community, member_in(community), body: "Another."), to: upstream)

      expect(first.reload.follows_memory_id).to eq(upstream.id)
      expect(second.reload.follows_memory_id).to eq(upstream.id)
      expect(MemoryLink.active.where(upstream: upstream).count).to eq(2)
    end

    it "links a memory to one upstream at most, and changes or clears it on the author's word" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      memory = follow(community_memory(community, writer, body: "What came after."), to: upstream)
      other = community_memory(community, upstream_author, body: "Other.")

      follow(memory, to: other)
      expect(memory.reload.follows_memory_id).to eq(other.id)
      follow(memory, to: nil)
      expect(memory.reload.follows_memory_id).to be_nil
      expect(MemoryLink.where(downstream: memory)).to be_empty
    end

    it "refuses an upstream the author can't see, from another community, itself, or one that follows it" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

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
      community = lakeside
      writer = member_in(community)

      other_community = lakeside
      create(:membership, workspace: other_community, user: writer)
      there = community_memory(other_community, member_in(other_community))
      memory = community_memory(community, writer)
      memory.follows_memory_id = there.id

      expect(memory.save).to be(false)
      expect(memory.errors).to be_added(:follows_memory_id, :not_visible)
    end

    it "answers the same for an upstream that doesn't exist as for one they can't see" do
      community = lakeside
      writer = member_in(community)

      memory = community_memory(community, writer)
      memory.follows_memory_id = Memory.maximum(:id) + 100

      expect(memory.save).to be(false)
      expect(memory.errors).to be_added(:follows_memory_id, :not_visible)
    end
  end

  describe "what can't be linked, which all reads the same" do
    it "answers :not_visible alike for an upstream they can't see, deleted, elsewhere, by someone they blocked, or missing" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)

      blocked_author = member_in(community)
      Block.create!(workspace: community, blocker: writer, blocked: blocked_author)
      other_community = lakeside
      create(:membership, workspace: other_community, user: writer)
      targets = {
        invisible: community_memory(community, upstream_author, visibility: "only_me").id,
        deleted: community_memory(community, upstream_author).tap(&:discard!).id,
        other_community: community_memory(other_community, member_in(other_community)).id,
        blocked: community_memory(community, blocked_author).id,
        nonexistent: Memory.unscoped.maximum(:id).to_i + 1000
      }

      details = targets.transform_values do |target_id|
        memory = community_memory(community, writer)
        memory.follows_memory_id = target_id
        memory.save
        memory.errors.details[:follows_memory_id]
      end

      expect(details.values.uniq).to eq([ [ { error: :not_visible } ] ])
    end
  end

  describe "loops" do
    def chain(*memories)
      memories.each_cons(2) { |down, up| follow(down, to: up) }
    end

    it "refuses a loop at any depth, without saying how the memories are related" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      top = upstream
      middle = community_memory(community, writer, body: "Middle.")
      bottom = community_memory(community, writer, body: "Bottom.")
      chain(bottom, middle, top)

      [ [ top, middle ], [ top, bottom ] ].each do |memory, target|
        memory.follows_memory_id = target.id
        expect(memory.save).to be(false)
        expect(memory.errors).to be_added(:follows_memory_id, :circular)
      end
      expect(I18n.t("activerecord.errors.models.memory.attributes.follows_memory_id.circular")).not_to match(/already follows/i)
    end

    it "finds a loop four memories deep" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      chain_of = Array.new(3) { |n| community_memory(community, writer, body: "Hop #{n}.") }
      chain(*chain_of, upstream)

      upstream.reload.follows_memory_id = chain_of.first.id
      expect(upstream.save).to be(false)
      expect(upstream.errors).to be_added(:follows_memory_id, :circular)
    end

    it "answers :not_visible when the way back passes through a memory the author can't see" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      top = upstream
      hidden_middle = community_memory(community, member_in(community), body: "Hidden middle.")
      bottom = community_memory(community, writer, body: "Bottom.")
      follow(hidden_middle, to: top)
      follow(bottom, to: hidden_middle)
      hidden_middle.update!(visibility: "only_me")

      top.reload.follows_memory_id = bottom.id
      expect(top.save).to be(false)
      expect(top.errors.details[:follows_memory_id]).to eq([ { error: :not_visible } ])
    end
  end

  describe "the link the form keeps" do
    it "reads the link afresh after a failed save, a reload and a second save" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      memory = follow(community_memory(community, writer, body: "What came after."), to: upstream)
      memory.follows_memory_id = community_memory(community, upstream_author, visibility: "only_me").id
      expect(memory.save).to be(false)

      expect(memory.reload.follows_memory_id).to eq(upstream.id)
      memory.update!(content_warning: "Grief")
      expect(memory.follows_memory_id).to eq(upstream.id)
    end

    it "lets the downstream author clear and follow the same upstream again, while an upstream removal is for good" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      memory = follow(community_memory(community, writer, body: "What came after."), to: upstream)
      follow(memory, to: nil)
      expect(follow(memory, to: upstream).reload.follows_memory_id).to eq(upstream.id)

      MemoryLink.active.sole.remove!(by: upstream_author)
      memory.reload.follows_memory_id = upstream.id
      expect(memory.save).to be(false)
      expect(memory.errors).to be_added(:follows_memory_id, :removed_by_upstream)
      expect(I18n.t("activerecord.errors.models.memory.attributes.follows_memory_id.removed_by_upstream")).not_to match(/author/i)
    end

    it "reads a removed pair as :not_visible once the upstream is out of the author's sight" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      memory = follow(community_memory(community, writer, body: "What came after."), to: upstream)
      MemoryLink.active.sole.remove!(by: upstream_author)
      upstream.update!(visibility: "only_me")

      memory.reload.follows_memory_id = upstream.id
      expect(memory.save).to be(false)
      expect(memory.errors.details[:follows_memory_id]).to eq([ { error: :not_visible } ])
    end
  end

  describe "each end, for every reason it is out of sight" do
    def hide(memory, reason, admin:, community:, viewer:)
      case reason
      when :blocked then Block.create!(workspace: community, blocker: memory.author, blocked: viewer)
      when :personally_hidden then memory.hide_for!(viewer)
      when :moderated then Flag.hide_directly!(memory, by: admin, reason: "harassment") && memory.update_columns(visibility: "only_me")
      when :removed_for_cause then community.memberships.find_by!(user: memory.author).remove_for_cause!(by: admin, reason: "Harassment.")
      when :deleted then memory.discard!
      end
    end

    %i[blocked personally_hidden moderated removed_for_cause deleted].each do |reason|
      it "hides the link at both ends when the upstream is out of sight because #{reason}" do
        community = lakeside
        upstream_author = member_in(community)
        writer = member_in(community)
        upstream = community_memory(community, upstream_author, body: "The regatta.")
        viewer = member_in(community)
        admin = member_in(community, :admin)

        memory = follow(community_memory(community, writer, body: "What came after."), to: upstream)
        hide(upstream, reason, admin:, community:, viewer:)

        expect(memory.follows_for(viewer)).to be_nil
        expect(upstream.related_for(viewer)).to eq([])
      end

      it "hides the link at both ends when the following memory is out of sight because #{reason}" do
        community = lakeside
        upstream_author = member_in(community)
        writer = member_in(community)
        upstream = community_memory(community, upstream_author, body: "The regatta.")
        viewer = member_in(community)
        admin = member_in(community, :admin)

        memory = follow(community_memory(community, writer, body: "What came after."), to: upstream)
        hide(memory, reason, admin:, community:, viewer:)

        expect(upstream.related_for(viewer)).to eq([])
        expect(memory.follows_for(viewer)).to be_nil
      end
    end
  end

  describe "removing a link" do
    it "lets the upstream author remove it, keeps the downstream, and refuses that pair again" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      memory = follow(community_memory(community, writer, body: "What came after."), to: upstream)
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
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      follow(community_memory(community, writer, body: "What came after."), to: upstream)
      link = MemoryLink.active.sole

      expect { link.remove!(by: writer) }.to raise_error(MemoryLink::NotTheirs)
      expect(link.reload.removed_at).to be_nil
    end
  end

  describe "reading a link" do
    it "shows each end only to a viewer who can see both" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      memory = follow(community_memory(community, writer, body: "What came after."), to: upstream)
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

    it "leaves out an end by someone the viewer blocked, and never an anonymous one, which would say who wrote it" do
      community = lakeside
      community.update!(anonymous_posting: true)
      blocked = member_in(community)
      viewer = member_in(community)
      middle = community_memory(community, member_in(community))
      above = community_memory(community, blocked)
      follow(middle, to: above)
      named = follow(community_memory(community, blocked), to: middle)
      unnamed = follow(community_memory(community, blocked, anonymous: true), to: middle)
      expect(middle.related_for(viewer)).to eq([ unnamed, named ])

      Block.create!(workspace: community, blocker: viewer, blocked: blocked)

      expect(middle.related_for(viewer)).to eq([ unnamed ])
      expect(middle.follows_for(viewer)).to be_nil
      above.update!(anonymous: true)
      expect(middle.follows_for(viewer)).to eq(above)
    end

    it "still shows a memory's own author what follows it from someone they blocked, to take the link off" do
      community = lakeside
      author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, author)
      memory = follow(community_memory(community, writer), to: upstream)

      Block.create!(workspace: community, blocker: author, blocked: writer)

      expect(upstream.related_for(author)).to eq([ memory ])
    end

    it "lists no memory whose link its upstream author took off" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      memory = follow(community_memory(community, writer, body: "What came after."), to: upstream)
      viewer = member_in(community)
      MemoryLink.active.sole.remove!(by: upstream_author)

      expect(upstream.related_for(viewer)).to eq([])
      expect(memory.follows_for(viewer)).to be_nil
    end

    it "lets the link go when the upstream is deleted and purged, and the downstream stands alone" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)
      upstream = community_memory(community, upstream_author, body: "The regatta.")

      memory = follow(community_memory(community, writer, body: "What came after."), to: upstream)
      upstream.discard!
      expect(memory.follows_for(member_in(community))).to be_nil

      Memory.purge_deleted(now: 91.days.from_now)

      expect(MemoryLink.where(downstream: memory)).to be_empty
      expect(memory.reload).to be_persisted
    end

    it "never folds or names the author of an anonymous end through the link" do
      community = lakeside
      upstream_author = member_in(community)
      writer = member_in(community)

      anonymous = community_memory(community, upstream_author, anonymous: true)
      memory = follow(community_memory(community, writer, body: "What came after."), to: anonymous)

      expect(memory.follows_for(member_in(community)).credit).to be_anonymous
      expect(MemoryLink.column_names).not_to include("author_id", "upstream_author_id", "downstream_author_id")
    end
  end
end
