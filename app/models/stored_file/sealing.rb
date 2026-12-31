class StoredFile < ApplicationRecord
  # An upload sealed before Active Storage sees it, as its original is. See /docs/developer/stored-files.
  module Sealing
    extend ActiveSupport::Concern

    # One fingerprint can't name two keys, so a file holds one set of sealed bytes: its upload's or its original's.
    class HasOriginal < StandardError; end
    class NotAwaitingUpload < StandardError; end

    SEALED_UPLOAD = Original::STORED_AS.merge(metadata: { identified: true, analyzed: true }).freeze

    class_methods do
      # The row first, since the seal is bound to its id; its own savepoint, so a caller that rescues keeps no row without its bytes.
      # Storage can refuse them only once the outermost transaction has committed, so the row is released there.
      def create_sealed!(io, **attributes)
        transaction(requires_new: true) do
          create!(**attributes).tap { |stored_file| stored_file.seal_upload!(io) { stored_file.release_unstored } }
        end
      end
    end

    # Replaces any upload the file has; the earlier one is purged once this commits, and kept if it rolls back.
    # The block runs if storage refuses the bytes, before the refusal is raised.
    def seal_upload!(io, &unstored)
      raise ArgumentError, "stored file is not saved, so it has no id to seal to" unless persisted?

      sealed = sealed_bytes(io)
      attach_sealed!(sealed, *blob_and_key(sealed), &unstored)
      self
    end

    # For an upload sent on its own after its row was made. Every pass over its bytes is made before the lock, which other writers wait on.
    def receive_upload!(io)
      sealed = sealed_bytes(io)
      blob, key_fingerprint = blob_and_key(sealed)
      received = nil
      with_lock do
        raise NotAwaitingUpload, "stored file #{id} is #{state}, or has its upload" unless awaiting_upload?
        # Asked again here: many files can be declared while there is room for one.
        workspace&.check_storage_room!(io.size)

        attach_sealed!(sealed, blob, key_fingerprint)
        received = upload.blob
      end
      self
    rescue StandardError
      sealed&.close
      take_off_unstored(received) if received
      raise
    end

    def awaiting_upload? = state == "waiting" && !upload.attached?

    def upload_sealed? = original_key_fingerprint.present? && upload.attached? && upload.content_type == Original::STORED_AS[:content_type]

    # Kept through a refusal, with its fingerprint: putting the key back opens it again.
    def upload_key_missing? = upload_sealed? && !original_key_fingerprint.in?(Original.held_fingerprints)

    # The sealed upload opened into a temporary file, as `opened_original` opens the original.
    def opened_upload = unsealed(upload)

    private

    # The blob reads the whole sealed file for its checksum, which takes longer than sealing it did.
    def blob_and_key(sealed)
      [ ActiveStorage::Blob.build_after_unfurling(io: sealed, **SEALED_UPLOAD), newest_key_fingerprint ]
    rescue StandardError
      sealed.close
      raise
    end

    def attach_sealed!(sealed, blob, key_fingerprint, &unstored)
      transaction do |current|
        current.after_rollback { sealed.close }
        if original_stored?
          sealed.close
          raise HasOriginal, "stored file #{id} already has an original"
        end

        # Written by the transaction, not by Active Storage's callback on this instance, which a reload or another instance loses.
        # A blob replaced before the commit is already being purged, so writing it would leave a file with no row.
        current.after_commit do
          blob.upload_without_unfurling(sealed) if blob.attachments.exists?
        rescue StandardError
          unstored&.call
          raise
        ensure
          sealed.close
        end
        # Written even when this instance already reads the same one: a refusal on another instance may have cleared the row's.
        original_key_fingerprint_will_change!
        update!(upload: blob, original_key_fingerprint: key_fingerprint)
      end
    end

    # Left on, an upload storage refused would keep the file from ever taking another. Never raises, so its caller can still raise why.
    def take_off_unstored(blob)
      stored_file = StoredFile.find(id)
      taken_off = stored_file.with_lock do
        next unless stored_file.upload_attachment&.blob_id == blob.id

        stored_file.upload.detach
        stored_file.update!(original_key_fingerprint: nil)
      end
      blob.purge_later if taken_off
    rescue StandardError => error
      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: id }, source: "stored_file.receive_upload")
    end

    # Never one String; a changed blob or a failed tag is Unreadable.
    def unsealed(attached)
      # The blob can be purged after the attachment was read: a removal elsewhere takes both.
      raise Original::Unreadable, "no #{attached.name} attached" unless attached.attached? && attached.blob

      opened = nil
      attached.open { |sealed| opened = Original.decrypt_file(sealed, stored_file_id: id) }
      opened
    rescue ActiveStorage::IntegrityError
      raise Original::Unreadable, "changed in storage"
    end

    def newest_key_fingerprint = Original.fingerprint(Original.key)

    # Asked of the database, since another run may have attached one after this file was read.
    def original_stored? = ActiveStorage::Attachment.exists?(record: self, name: "original")

    # An upload is kept under the key that sealed it; only an original cleaned again moves to the newest key.
    def keeps_sealed_bytes?
      upload_sealed? || (!upload.attached? && original.attached? && original_key_fingerprint == newest_key_fingerprint)
    end

    # Detached first, so nothing is left as the upload for a purge to find. With neither, the file keeps the original it has.
    def keep_original(newly_sealed)
      newly_sealed ||= upload.blob.tap { upload.detach } if upload_sealed?
      original.attach!(newly_sealed) if newly_sealed
    end

    # An io with no path is sealed in memory, so its plaintext never gets a file; a large upload comes as a file with a path.
    # An uploaded file answers `path` by asking what it wraps, which may have none.
    def sealed_bytes(io)
      io = io.tempfile if io.respond_to?(:tempfile)
      io.rewind
      path = io.path if io.respond_to?(:path)
      return sealed_file(path).tap(&:unlink) if path

      bytes = io.read
      StringIO.new(Timing.publish("seal", self, bytes: bytes.bytesize) { Original.encrypt(bytes, stored_file_id: id) })
    end

    def sealed_file(path)
      Timing.publish("seal", self, bytes: File.size(path)) { Original.encrypt_file(path, stored_file_id: id) }
    end
  end
end
