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
    # Before the outermost commit, never reload this file or save its row through another instance: the sealed bytes would be lost.
    def seal_upload!(io)
      raise ArgumentError, "stored file is not saved, so it has no id to seal to" unless persisted?

      sealed = sealed_bytes(io)
      transaction do |current|
        current.after_commit { sealed.close }
        current.after_rollback { sealed.close }
        update!(upload: { io: sealed, **SEALED_UPLOAD }, original_key_fingerprint: Original.fingerprint(Original.key))
      end
      self
    end

    def upload_sealed? = upload.attached? && upload.content_type == Original::STORED_AS[:content_type]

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
