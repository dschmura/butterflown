class Memory
  # Memories their author deleted, gone for good 90 days on, with everything under them. Moderation records keep
  # their history without the content, and a reflection kept as its writer's own memory stays. See /docs/developer/memories.
  module Purging
    extend ActiveSupport::Concern

    DELETED_KEPT_FOR = 90.days

    included do
      scope :deleted_past_the_hold, ->(now:) { discarded.where(discarded_at: ..(now - DELETED_KEPT_FOR)) }
    end

    class_methods do
      # One memory that can't be purged is reported, and the sweep goes on.
      def purge_deleted(now: Time.current)
        deleted_past_the_hold(now: now).find_each do |memory|
          purge_if_still_deleted(memory, now: now)
        rescue StandardError => error
          Rails.error.report(error, context: { memory_id: memory.id })
        end
      end

      # Re-asked inside its transaction: one brought back meanwhile stays. Anything still open about it is settled
      # as removed in the same transaction, as a deletion settles it.
      def purge_if_still_deleted(memory, now:)
        transaction do
          next false unless deleted_past_the_hold(now: now).exists?(memory.id)

          memory.settle_open_moderation!
          memory.destroy!
          true
        end
      end
    end

    # The author's delete, and only theirs: the purge counts 90 days from it, so deleting again keeps the date,
    # even when two deletes race (only the row still undeleted is written).
    def discard!
      now = Time.current
      self.class.where(id: id, discarded_at: nil).update_all(discarded_at: now, updated_at: now)
      reload
      true
    end

    def settle_open_moderation!
      resource_ids = resources.ids
      Flag.open.where(flaggable: self)
        .or(Flag.open.where(flaggable_type: "MemoryResource", flaggable_id: resource_ids))
        .or(Flag.open.where(flaggable_type: "Comment", flaggable_id: comments.ids)).find_each(&:settle_by_removal!)
      RemovalRequest.open.where(memory_resource_id: resource_ids).find_each(&:settle_by_removal!)
    end
  end
end
