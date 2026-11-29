class MemoryResource < ApplicationRecord
  module Photo
    # A photo's original upload, encrypted before Active Storage ever sees it (AES-256-GCM, a fresh nonce each
    # time), with a key derived from the app's Active Record encryption key. See /docs/developer/memories.
    module Original
      class Unreadable < StandardError; end

      CIPHER = "aes-256-gcm"
      NONCE_BYTES = 12
      TAG_BYTES = 16
      # Its own key: what Active Record encrypts never shares one with these files.
      KEY_INFO = "memory photo originals"
      STORED_AS = { filename: "original", content_type: "application/octet-stream" }.freeze
      EXTENSIONS = { "image/jpeg" => "jpg", "image/png" => "png", "image/gif" => "gif", "image/webp" => "webp",
                     "image/heic" => "heic", "image/heif" => "heif" }.freeze

      module_function

      # The newest key encrypts; every key the app still holds is tried to decrypt, so rotation keeps old ones readable.
      def key = keys.last

      def keys
        Array(ActiveRecord::Encryption.config.primary_key).map do |primary|
          ActiveRecord::Encryption.key_generator.derive_key_from("#{primary}|#{KEY_INFO}", length: 32)
        end
      end

      # Nonce, then tag, then ciphertext.
      def encrypt(bytes)
        cipher = OpenSSL::Cipher.new(CIPHER).encrypt
        cipher.key = key
        nonce = cipher.random_iv
        cipher.auth_data = KEY_INFO
        ciphertext = cipher.update(bytes) + cipher.final
        nonce + cipher.auth_tag(TAG_BYTES) + ciphertext
      end

      def decrypt(stored)
        raise Unreadable, "too short" if stored.nil? || stored.bytesize < NONCE_BYTES + TAG_BYTES

        keys.reverse_each do |candidate|
          return open_with(candidate, stored)
        rescue OpenSSL::Cipher::CipherError
          next
        end
        raise Unreadable, "not ours, or changed"
      end

      def open_with(candidate, stored)
        cipher = OpenSSL::Cipher.new(CIPHER).decrypt
        cipher.key = candidate
        cipher.iv = stored.byteslice(0, NONCE_BYTES)
        cipher.auth_tag = stored.byteslice(NONCE_BYTES, TAG_BYTES)
        cipher.auth_data = KEY_INFO
        cipher.update(stored.byteslice((NONCE_BYTES + TAG_BYTES)..)) + cipher.final
      end

      def filename_for(content_type) = "original.#{EXTENSIONS.fetch(content_type, 'bin')}"
    end
  end
end
