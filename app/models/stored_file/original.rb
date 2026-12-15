class StoredFile < ApplicationRecord
  # A stored file's original, encrypted before Active Storage sees it (AES-256-GCM, a fresh nonce each time,
  # bound to its record), with a key derived from the app's Active Record key. See /docs/developer/stored-files.
  module Original
    class Unreadable < StandardError; end

    CIPHER = "aes-256-gcm"
    NONCE_BYTES = 12
    TAG_BYTES = 16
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

    # Nonce, then tag, then ciphertext. Bound to its record, so it opens under no other stored file.
    def encrypt(bytes, stored_file_id:)
      cipher = OpenSSL::Cipher.new(CIPHER).encrypt
      cipher.key = key
      nonce = cipher.random_iv
      cipher.auth_data = bound_to(stored_file_id)
      ciphertext = cipher.update(bytes) + cipher.final
      nonce + cipher.auth_tag(TAG_BYTES) + ciphertext
    end

    def decrypt(stored, stored_file_id:)
      raise Unreadable, "too short" if stored.nil? || stored.bytesize < NONCE_BYTES + TAG_BYTES

      keys.reverse_each do |candidate|
        return open_with(candidate, stored, stored_file_id)
      rescue OpenSSL::Cipher::CipherError
        next
      end
      raise Unreadable, "not ours, or changed"
    end

    def open_with(candidate, stored, stored_file_id)
      cipher = OpenSSL::Cipher.new(CIPHER).decrypt
      cipher.key = candidate
      cipher.iv = stored.byteslice(0, NONCE_BYTES)
      cipher.auth_tag = stored.byteslice(NONCE_BYTES, TAG_BYTES)
      cipher.auth_data = bound_to(stored_file_id)
      cipher.update(stored.byteslice((NONCE_BYTES + TAG_BYTES)..)) + cipher.final
    end

    def bound_to(stored_file_id) = "#{KEY_INFO}|#{stored_file_id}"
  end
end
