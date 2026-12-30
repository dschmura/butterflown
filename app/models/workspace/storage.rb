class Workspace < ApplicationRecord
  # How many bytes of files a workspace keeps, and whether more fit. See /docs/developer/files-setup.
  module Storage
    extend ActiveSupport::Concern

    class Full < StandardError; end

    # Nil for no limit. A fork that sells storage by plan overrides this.
    def storage_limit = StoredFiles.config.workspace_storage

    def storage_used
      kept = ActiveStorage::Attachment.where(record_type: StoredFile.polymorphic_name, record_id: StoredFile.where(workspace_id: id).select(:id))
      ActiveStorage::Blob.where(id: kept.select(:blob_id)).sum(:byte_size)
    end

    def storage_room_for?(bytes)
      needed = bytes + storage_promised
      (storage_limit.nil? || storage_used + needed <= storage_limit) && StoredFiles.app_room_for?(needed)
    end

    def check_storage_room!(bytes)
      raise Full, "workspace #{id} has no room for #{bytes} bytes" unless storage_room_for?(bytes)
    end

    private

    # A copy is queued before its bytes are stored, so quick saves would otherwise all count the same room.
    def storage_promised
      unmade = StoredFile.where(workspace_id: id, state: "processing").where.missing(:original_attachment)
      StoredFile.where(id: unmade.select(:id)).joins(copied_from: { original_attachment: :blob }).sum("active_storage_blobs.byte_size")
    end
  end
end
