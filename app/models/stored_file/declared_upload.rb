class StoredFile < ApplicationRecord
  # What a browser declared of a file before sending it, signed into the address it sends to. See /docs/developer/stored-files.
  class DeclaredUpload < Data.define(:stored_file_id, :byte_size, :checksum)
    class TooLarge < StandardError; end
    class Mismatched < StandardError; end

    PURPOSE = :stored_file_upload
    # The token is read only once the whole body has arrived, so this outlasts the slowest send the Dockerfile's timeouts allow.
    LIFETIME = 1.hour

    def self.from_token(token)
      declared = ActiveStorage.verifier.verified(token, purpose: PURPOSE) if token.is_a?(String)
      new(**declared.symbolize_keys) if declared
    end

    def token = ActiveStorage.verifier.generate(to_h, purpose: PURPOSE, expires_in: LIFETIME)

    # Yields the bytes, checked, in a temporary file with a name: sealing reads one by its path, and anything else whole into memory.
    def received(io)
      Tempfile.create("upload", binmode: true) do |plain|
        copy_checked(io, plain)
        yield plain
      end
    end

    private

    # Counted as they arrive, whatever Content-Length said, and stopped at the first byte past the declared size.
    def copy_checked(io, plain)
      digest = ActiveStorage.checksum_implementation.new
      counted = 0
      piece = String.new(capacity: Original::CHUNK_BYTES, encoding: Encoding::BINARY)
      while io&.read(Original::CHUNK_BYTES, piece)
        counted += piece.bytesize
        raise TooLarge, "more than the #{byte_size} bytes declared" if counted > byte_size

        digest << piece
        plain.write(piece)
      end
      raise Mismatched, "#{counted} bytes, not the #{byte_size} declared" unless counted == byte_size
      raise Mismatched, "not the bytes declared" unless digest.base64digest == checksum
    end
  end
end
