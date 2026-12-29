# Included into Active Storage's stock blob and representation controllers: memory photos and files in a memory's
# words answer not found there; only this app's own controllers serve them. See /docs/developer/memories.
module RefusesMemoryPhotoBlobs
  extend ActiveSupport::Concern

  included do
    before_action :refuse_memory_photo_blob
  end

  private

  def refuse_memory_photo_blob
    head :not_found if @blob.metadata[WrittenWords::UPLOADED_BY].present? ||
      ActiveStorage::Attachment.exists?(blob_id: [ @blob.id, *made_from ], record_type: %w[MemoryResource Photo], name: %w[photo photo_original image image_original])
  end

  # The blob this one is a smaller copy of, when it is one.
  def made_from
    copies = ActiveStorage::Attachment.where(blob_id: @blob.id, record_type: "ActiveStorage::VariantRecord")
    ActiveStorage::VariantRecord.where(id: copies.select(:record_id)).pluck(:blob_id)
  end
end
