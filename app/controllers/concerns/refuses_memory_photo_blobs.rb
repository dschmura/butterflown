# Included into Active Storage's stock blob and representation controllers: a memory photo's blob, or its
# encrypted original, answers not found there; only this app's own controllers serve them. See /docs/developer/memories.
module RefusesMemoryPhotoBlobs
  extend ActiveSupport::Concern

  included do
    before_action :refuse_memory_photo_blob
  end

  private

  def refuse_memory_photo_blob
    head :not_found if ActiveStorage::Attachment.exists?(blob_id: @blob.id, record_type: "MemoryResource", name: %w[photo photo_original])
  end
end
