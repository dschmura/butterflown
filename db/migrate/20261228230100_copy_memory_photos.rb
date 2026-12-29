class CopyMemoryPhotos < ActiveRecord::Migration[8.2]
  # Every photo on a memory gets a record of its contributor's own, holding the same stored files, so nothing is
  # uploaded or encrypted again. Encrypted columns are copied as they are stored. See /docs/developer/memories.
  FILES = { "photo" => "image", "photo_original" => "image_original" }.freeze

  class Part < ActiveRecord::Base
    self.table_name = "memory_resources"
  end

  class Copy < ActiveRecord::Base
    self.table_name = "photos"
  end

  class Attached < ActiveRecord::Base
    self.table_name = "active_storage_attachments"
  end

  def up
    Part.where(kind: "photo", photo_id: nil).find_each do |part|
      Part.transaction do
        copy = Copy.create!(owner_id: part.contributor_id, description: part.alt_text, taken_on: part.taken_on, place: part.place,
          cleaned_at: part.photo_cleaned_at, original_content_type: part.original_content_type,
          original_key_fingerprint: part.original_key_fingerprint, created_at: part.created_at, updated_at: part.updated_at)
        Attached.where(record_type: "MemoryResource", record_id: part.id, name: FILES.keys).find_each do |file|
          Attached.create!(record_type: "Photo", record_id: copy.id, name: FILES.fetch(file.name), blob_id: file.blob_id, created_at: file.created_at)
        end
        part.update_columns(photo_id: copy.id)
      end
    end
  end

  # The memory's photos keep their files: only the copies' hold on them goes. One in no memory has nothing else.
  def down
    alone = Copy.where.not(id: Part.where.not(photo_id: nil).select(:photo_id)).count
    raise ActiveRecord::IrreversibleMigration, "#{alone} photos are in no memory, and undoing this would delete them" if alone.positive?

    Attached.where(record_type: "Photo").delete_all
    Part.where.not(photo_id: nil).update_all(photo_id: nil)
    Copy.delete_all
  end
end
