class Memory
  # What admins can do to a memory beyond what its audience allows. See /docs/developer/moderation.
  module Moderated
    extend ActiveSupport::Concern

    included do
      # Nullified, not deleted: what was flagged and revealed stays on the admins' record.
      has_many :flags, as: :flaggable, dependent: :nullify
      has_many :author_reveals, dependent: :nullify
    end

    # Returns the author only once the reveal and its audit row are written; MemoryPolicy#reveal_author? decides who may ask.
    def reveal_author_to!(admin, reason:, through:)
      author_reveals.create!(revealed_by: admin, reason: reason, moderation_item: through)
      author
    end

    # The open flags on it or its resources, and the open removal requests to the admins about its resources.
    def open_moderation_items
      Flag.open.where(flaggable: self).or(Flag.open.where(flaggable_type: "MemoryResource", flaggable_id: resources.select(:id))).to_a +
        RemovalRequest.open.where(recipients: "admins", memory_resource_id: resources.select(:id)).to_a
    end
  end
end
