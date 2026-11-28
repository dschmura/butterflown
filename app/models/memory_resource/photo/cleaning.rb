class MemoryResource < ApplicationRecord
  module Photo
    # Re-encodes an upload as a JPEG stripped of its metadata, the location a phone embeds with it, through
    # Active Storage's configured transformer, so it decodes in the Hot Cell when that is on. See /docs/developer/memories.
    module Cleaning
      # Only vips strips with `strip: true`; under any other processor uploads are refused, not stored raw.
      STRIPPING_TRANSFORMERS = %w[ActiveStorage::Transformers::Vips ActiveStorage::HotCell::Client::Transformers::Image::Vips].freeze
      FAILURES = %w[Vips::Error ImageProcessing::Error HotCell::PermanentFailure HotCell::TransientFailure].freeze
      # APP1 holds EXIF and XMP, APP13 holds IPTC: none may survive cleaning.
      METADATA_SEGMENTS = [ 0xE1, 0xED ].freeze
      START_OF_SCAN = 0xDA

      module_function

      # The bytes and name of a fresh upload; nil for a blob already stored, which no cleaning could have touched.
      def upload_of(attachable)
        case attachable
        when Hash
          { io: attachable[:io], filename: attachable[:filename].to_s, content_type: attachable[:content_type].to_s } if attachable[:io]
        when ActionDispatch::Http::UploadedFile, Rack::Test::UploadedFile
          { io: attachable, filename: attachable.original_filename.to_s, content_type: attachable.content_type.to_s }
        end
      end

      # The cleaned JPEG's bytes, or nil when it isn't an image it may decode, or anything is left behind.
      def clean(upload)
        return unless ApplicationRecord::IMAGE_CONTENT_TYPES.include?(upload[:content_type])
        return unless STRIPPING_TRANSFORMERS.include?(ActiveStorage.variant_transformer&.name)

        cleaned = Tempfile.create([ "upload", File.extname(upload[:filename]) ], binmode: true) do |source|
          IO.copy_stream(upload[:io], source)
          source.rewind
          ActiveStorage.variant_transformer.new(saver: { strip: true }).transform(source, format: "jpg") { |output| output.read }
        end
        cleaned if metadata_free?(cleaned)
      rescue *FAILURES.filter_map(&:safe_constantize)
        nil
      end

      # Reads the JPEG's segment headers, never its pixels, so checking decodes nothing.
      def metadata_free?(bytes)
        return false unless bytes&.byteslice(0, 2)&.bytes == [ 0xFF, 0xD8 ]

        position = 2
        while position + 4 <= bytes.bytesize
          return false unless bytes.getbyte(position) == 0xFF

          marker = bytes.getbyte(position + 1)
          return true if marker == START_OF_SCAN
          return false if METADATA_SEGMENTS.include?(marker)

          position += 2 + bytes.byteslice(position + 2, 2).unpack1("n")
        end
        false
      end

      def jpeg_name(filename) = "#{File.basename(filename.presence || 'photo', '.*')}.jpg"
    end
  end
end
