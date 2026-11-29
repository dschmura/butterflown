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
      # Re-asked per memory inside its transaction: one brought back meanwhile stays.
      def purge_deleted(now: Time.current)
        deleted_past_the_hold(now: now).find_each do |memory|
          transaction { memory.destroy! if deleted_past_the_hold(now: now).exists?(memory.id) }
        end
      end
    end
  end
end
