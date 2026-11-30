class Memory
  # A memory that follows from another, and the memories that follow from it. Each end is shown only to a viewer
  # who can see both, so a link never says that a memory they can't see exists. See /docs/developer/memories.
  module Linking
    extend ActiveSupport::Concern

    # How far up a chain of links a new link looks for itself, so a chain can never loop.
    CHAIN_LIMIT = 50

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

    # The memory this one follows, only when the viewer can see both.
    def follows_for(viewer)
      upstream_id = follows_memory_id
      return unless upstream_id && in_sight_of?(viewer)

      Memory.visible_to(viewer).find_by(id: upstream_id)
    end

    # The memories that follow this one and the viewer can see, newest first; nothing about the rest.
    def related_for(viewer)
      return Memory.none unless in_sight_of?(viewer)

      Memory.visible_to(viewer).where(id: MemoryLink.active.where(upstream_id: id).select(:downstream_id))
        .order(created_at: :desc, id: :desc)
    end

    private

    def in_sight_of?(viewer) = seen_by?(viewer) || Memory.visible_to(viewer).exists?(id)

    # An upstream the author can see, in this community, that isn't this memory or downstream of it, and not a pair
    # its upstream author took apart. A missing one reads like one they can't see.
    def follows_a_memory_in_sight
      return if @follows_memory_id.nil? || @follows_memory_id == MemoryLink.active.where(downstream_id: id).pick(:upstream_id)

      in_sight = @follows_memory_id != id && Memory.visible_to(author).where(workspace_id: workspace_id).exists?(@follows_memory_id)
      return errors.add(:follows_memory_id, :not_visible) unless in_sight
      return unless persisted?

      if MemoryLink.where(downstream_id: id, upstream_id: @follows_memory_id).where.not(removed_at: nil).exists?
        errors.add(:follows_memory_id, :removed_by_upstream)
      elsif chain_above(@follows_memory_id).include?(id)
        errors.add(:follows_memory_id, :circular)
      end
    end

    def chain_above(start)
      CHAIN_LIMIT.times.each_with_object([ start ]) do |_, chain|
        above = MemoryLink.active.where(downstream_id: chain.last).pick(:upstream_id)
        break chain if above.nil? || chain.include?(above)

        chain << above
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
