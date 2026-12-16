class StoredFile < ApplicationRecord
  # A stored file's original, encrypted before Active Storage sees it (AES-256-GCM, a fresh nonce each time,
  # bound to its record), with a key derived from the app's Active Record key. See /docs/developer/stored-files.
  module Original
    class Unreadable < StandardError; end

    CIPHER = "aes-256-gcm"
    NONCE_BYTES = 12
    TAG_BYTES = 16
    HEADER_BYTES = NONCE_BYTES + TAG_BYTES
    # A file is sealed and opened this much at a time, so a long recording never sits whole in memory.
    CHUNK_BYTES = 1.megabyte
    # Its own key: what Active Record encrypts never shares one with these files.
    KEY_INFO = "stored file originals"
    # Never identified from its bytes: a random nonce leads, and now and then it looks like some other kind of file.
    STORED_AS = { filename: "original", content_type: "application/octet-stream", identify: false }.freeze

    module_function

    # The newest key encrypts; every key the app still holds is tried to decrypt, so rotation keeps old ones readable.
    def key = keys.last

    def keys
      Array(ActiveRecord::Encryption.config.primary_key).map do |primary|
        ActiveRecord::Encryption.key_generator.derive_key_from("#{primary}|#{KEY_INFO}", length: 32)
      end
    end

    # Which key, without the key: the first 8 bytes of its SHA-256, in hex.
    def fingerprint(candidate) = OpenSSL::Digest::SHA256.hexdigest(candidate).first(16)

    def fingerprints = keys.map { |candidate| fingerprint(candidate) }

    # Files holding bytes sealed with a key the app no longer holds. Earlier versions left a refused file its fingerprint and no bytes.
    # An app with no usable key holds none, so every sealed file counts; sealing still raises.
    def unreadable
      sealed_bytes = ActiveStorage::Attachment.where(record_type: StoredFile.polymorphic_name, name: %w[upload original])
                                              .where("active_storage_attachments.record_id = stored_files.id")
      StoredFile.where.not(original_key_fingerprint: [ nil, *held_fingerprints ]).where(sealed_bytes.arel.exists)
    end

    def unreadable_count = unreadable.count

    def held_fingerprints
      fingerprints
    rescue ActiveRecord::Encryption::Errors::Configuration
      []
    end

    # Nonce, then tag, then ciphertext. Bound to its record, so it opens under no other stored file.
    def encrypt(bytes, stored_file_id:)
      cipher, nonce = sealing(stored_file_id)
      ciphertext = cipher.update(bytes) + cipher.final
      nonce + cipher.auth_tag(TAG_BYTES) + ciphertext
    end

    # The same layout, a piece at a time: the tag is known only at the end, so its bytes are reserved and written back.
    def encrypt_file(path, stored_file_id:)
      cipher, nonce = sealing(stored_file_id)
      sealed = Tempfile.new("sealed", binmode: true)
      write_all(sealed, nonce + ("\0" * TAG_BYTES))
      File.open(path, "rb") { |plain| each_piece(plain, cipher) { write_all(sealed, it) } }
      write_all(sealed, cipher.final)
      sealed.sysseek(NONCE_BYTES)
      write_all(sealed, cipher.auth_tag(TAG_BYTES))
      sealed.tap(&:rewind)
    rescue StandardError
      sealed&.close!
      raise
    end

    def decrypt(stored, stored_file_id:)
      raise Unreadable, "too short" if stored.nil? || stored.bytesize < HEADER_BYTES

      keys.reverse_each do |candidate|
        return open_with(candidate, stored, stored_file_id)
      rescue OpenSSL::Cipher::CipherError
        next
      end
      raise Unreadable, "not ours, or changed"
    end

    # Opens a sealed file into a new temporary file, handed back only once the tag has checked every piece. The plaintext
    # never has a name on disk: the file is unlinked as it is made and only its descriptor is kept.
    def decrypt_file(io, stored_file_id:)
      io.rewind
      header = io.read(HEADER_BYTES)
      raise Unreadable, "too short" if header.nil? || header.bytesize < HEADER_BYTES

      keys.reverse_each do |candidate|
        return open_file_with(candidate, io, header, stored_file_id)
      rescue OpenSSL::Cipher::CipherError
        next
      end
      raise Unreadable, "not ours, or changed"
    end

    def open_with(candidate, stored, stored_file_id)
      cipher = opening(candidate, stored.byteslice(0, HEADER_BYTES), stored_file_id)
      cipher.update(stored.byteslice(HEADER_BYTES..)) + cipher.final
    end

    def open_file_with(candidate, io, header, stored_file_id)
      cipher = opening(candidate, header, stored_file_id)
      opened = Tempfile.new("opened", binmode: true).tap(&:unlink)
      io.seek(HEADER_BYTES)
      each_piece(io, cipher) { write_all(opened, it) }
      write_all(opened, cipher.final)
      opened.tap(&:rewind)
    rescue StandardError
      opened&.close!
      raise
    end

    def sealing(stored_file_id)
      cipher = OpenSSL::Cipher.new(CIPHER).encrypt
      cipher.key = key
      nonce = cipher.random_iv
      cipher.auth_data = bound_to(stored_file_id)
      [ cipher, nonce ]
    end

    def opening(candidate, header, stored_file_id)
      cipher = OpenSSL::Cipher.new(CIPHER).decrypt
      cipher.key = candidate
      cipher.iv = header.byteslice(0, NONCE_BYTES)
      cipher.auth_tag = header.byteslice(NONCE_BYTES, TAG_BYTES)
      cipher.auth_data = bound_to(stored_file_id)
      cipher
    end

    # Unbuffered: measured on 120 MB, IO#write grew the process by about 60 MB and syswrite by about 1.
    def write_all(file, bytes)
      written = file.syswrite(bytes)
      written += file.syswrite(bytes.byteslice(written..)) while written < bytes.bytesize
    end

    # Each piece through the cipher, in two buffers refilled every time, so nothing is left for the collector to find.
    def each_piece(io, cipher)
      piece = String.new(capacity: CHUNK_BYTES, encoding: Encoding::BINARY)
      ciphered = String.new(capacity: CHUNK_BYTES + TAG_BYTES, encoding: Encoding::BINARY)
      yield cipher.update(piece, ciphered) while io.read(CHUNK_BYTES, piece)
    end

    def bound_to(stored_file_id) = "#{KEY_INFO}|#{stored_file_id}"
  end
end
