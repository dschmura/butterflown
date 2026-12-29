class Photo < ApplicationRecord
  # How much room a person has for photos in no memory, from config/your_photos.yml. One in a memory doesn't count.
  # Photos coming off memories can pass it: nothing is ever deleted for that. See /docs/developer/memories.
  class Allowance
    def self.bytes = Rails.application.config_for(:your_photos)[:megabytes].megabytes

    def initialize(owner)
      @owner = owner
    end

    def total = self.class.bytes

    # The original counts with the cleaned copy.
    def used
      ActiveStorage::Blob.joins(:attachments)
        .where(active_storage_attachments: { record_type: "Photo", record_id: @owner.photos.in_no_memory.select(:id) }).sum(:byte_size)
    end

    def left = [ total - used, 0 ].max
  end
end
