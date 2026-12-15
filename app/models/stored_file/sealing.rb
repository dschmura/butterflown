class StoredFile < ApplicationRecord
  # An upload sealed before Active Storage sees it, as its original is. See /docs/developer/stored-files.
  module Sealing
    extend ActiveSupport::Concern

    SEALED_UPLOAD = Original::STORED_AS.merge(metadata: { identified: true, analyzed: true }).freeze

    class_methods do
      # The row first, since the seal is bound to its id; its own savepoint, so a caller that rescues keeps no row without its bytes.
      def create_sealed!(io, **attributes)
        transaction(requires_new: true) { create!(**attributes).seal_upload!(io) }
      end
    end

    # Replaces any upload the file has; the earlier one is purged once this commits, and kept if it rolls back.
    def seal_upload!(io)
      raise ArgumentError, "stored file is not saved, so it has no id to seal to" unless persisted?

      sealed = sealed_bytes(io)
      transaction do |current|
        current.after_rollback { sealed.close }
        blob = ActiveStorage::Blob.build_after_unfurling(io: sealed, **SEALED_UPLOAD)
        # Written by the transaction, not by Active Storage's callback on this instance, which a reload or another instance loses.
        # A blob replaced before the commit is already being purged, so writing it would leave a file with no row.
        current.after_commit do
          blob.upload_without_unfurling(sealed) if blob.attachments.exists?
        ensure
          sealed.close
        end
        update!(upload: blob, original_key_fingerprint: Original.fingerprint(Original.key))
      end
      self
    end

    def upload_sealed? = original_key_fingerprint.present? && upload.attached? && upload.content_type == Original::STORED_AS[:content_type]

    private

    # An io with no path is sealed in memory, so its plaintext never gets a file; a large upload comes as a file with a path.
    def sealed_bytes(io)
      io.rewind
      path = io.path if io.respond_to?(:path)
      return StringIO.new(Original.encrypt(io.read, stored_file_id: id)) unless path

      Original.encrypt_file(path, stored_file_id: id).tap(&:unlink)
    end
  end
end
