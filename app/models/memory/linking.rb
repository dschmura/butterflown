class Memory
  # A memory that follows from another, and the memories that follow from it. Each end is shown only to a viewer
  # who can see both, so a link never says that a memory they can't see exists. See /docs/developer/memories.
  module Linking
    extend ActiveSupport::Concern

    # How many recent memories the form's picker offers, besides the one already chosen.
    PICKER_LIMIT = 100

    class_methods do
      # What an author may say their memory follows from: memories they see in this community, as their feed
      # shows them, newest first, never the memory itself.
      def followable_by(author, workspace:, except: nil)
        visible_to(author).hiding_authors_blocked_by(author).where(workspace: workspace).where.not(id: except&.id)
          .order(created_at: :desc, id: :desc)
      end
    end

    included do
      validate :follows_a_memory_in_sight, if: -> { @following }
      after_save :keep_the_link, if: -> { @following }
    end

    def follows_memory_id
      return @follows_memory_id if defined?(@follows_memory_id)

      persisted? ? MemoryLink.active.where(downstream_id: id).pick(:upstream_id) : nil
    end

    # From the author's form: an upstream's id, or blank for none.
    def follows_memory_id=(value)
      @following = true
      @follows_memory_id = value.presence&.to_i
    end

    def reload(*)
      super.tap do
        remove_instance_variable(:@follows_memory_id) if defined?(@follows_memory_id)
        @following = false
      end
    end

    # The memory this one follows, only when the viewer can see both and hasn't blocked its named author.
    def follows_for(viewer)
      upstream_id = follows_memory_id
      return unless upstream_id && in_sight_of?(viewer)

      Memory.visible_to(viewer).hiding_authors_blocked_by(viewer).find_by(id: upstream_id)
    end

    # The memories that follow this one and the viewer can see, newest first; nothing about the rest. Its own author
    # is shown those by someone they blocked too, since everyone else is and only they can take the link off.
    def related_for(viewer)
      return Memory.none unless in_sight_of?(viewer)

      following = Memory.visible_to(viewer).where(id: MemoryLink.active.where(upstream_id: id).select(:downstream_id))
      following = following.hiding_authors_blocked_by(viewer) unless viewer.id == author_id
      following.order(created_at: :desc, id: :desc)
    end

    private

    def in_sight_of?(viewer) = seen_by?(viewer) || Memory.visible_to(viewer).exists?(id)

    # Only what the picker offers, not a pair taken apart, never one leading back here. Anything else, a missing
    # one or a loop through a memory out of their sight included, reads as not_visible. /docs/developer/memories
    def follows_a_memory_in_sight
      return if @follows_memory_id.nil? || @follows_memory_id == MemoryLink.active.where(downstream_id: id).pick(:upstream_id)

      offered = Memory.followable_by(author, workspace: workspace, except: (self if persisted?)).exists?(@follows_memory_id)
      return errors.add(:follows_memory_id, :not_visible) unless offered
      return unless persisted?

      if MemoryLink.where(downstream_id: id, upstream_id: @follows_memory_id).where.not(removed_at: nil).exists?
        errors.add(:follows_memory_id, :removed_by_upstream)
      elsif (way_back = way_back_from(@follows_memory_id))
        visible = Memory.visible_to(author).where(id: way_back).count == way_back.size
        errors.add(:follows_memory_id, visible ? :circular : :not_visible)
      end
    end

    # The memories from `start` up the links to this one, or nil if the chain never comes back. Each memory is
    # visited once, so any loop, at any depth, ends the walk.
    def way_back_from(start)
      visited = [ start ]
      while (above = MemoryLink.active.where(downstream_id: visited.last).pick(:upstream_id))
        return visited if above == id
        return if visited.include?(above)

        visited << above
      end
    end

    # The author's own change replaces or clears the link outright; only an upstream author's removal is kept.
    # Afterwards the link itself is the answer, so a removal by the upstream author is seen at once.
    def keep_the_link
      @following = false
      wanted = remove_instance_variable(:@follows_memory_id)
      current = MemoryLink.active.find_by(downstream_id: id)
      return if current&.upstream_id == wanted

      current&.destroy!
      MemoryLink.create!(downstream_id: id, upstream_id: wanted, workspace_id: workspace_id) if wanted
    end
  end
end
