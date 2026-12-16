class StoredFile < ApplicationRecord
  # Makes the moving copy of an animated GIF or WebP, as one WebP with nothing it carried but its frames.
  # The still copy is Cleaning's. See /docs/developer/stored-files.
  module AnimationCleaning
    SOURCE_TYPES = %w[image/gif image/webp].freeze
    CONTENT_TYPE = "image/webp"
    # What an animated WebP needs; EXIF, XMP, ICCP or a chunk we don't know refuses it.
    CHUNKS = %w[VP8X ANIM ANMF].freeze

    module_function

    # 1 for a still image, and for a type whose pages are not frames, such as HEIC.
    def frames_in(source) = SOURCE_TYPES.include?(Cleaning.sniffed_type(source)) ? Cleaning.header_of(source.path).pages : 1

    # Not turned upright, since that would turn the whole strip of frames and not each one. Every frame counts towards the pixels.
    def clean(source, pixels:, longest_side:)
      header = Cleaning.header_of(source.path)
      raise Cleaning::Refused.new(:too_many_pixels) if header.width * header.height * header.pages > pixels

      source.rewind
      transformer = ActiveStorage.variant_transformer.new(colourspace: :srgb, resize_to_limit: [ longest_side, longest_side ],
                                                          loader: { n: -1, autorot: false }, saver: { strip: true })
      transformer.transform(source, format: "webp") do |output|
        bytes = output.read
        raise Cleaning::Refused.new(:not_cleaned) unless frames_alone?(bytes)

        image = Vips::Image.new_from_buffer(bytes, "")
        Cleaning::Cleaned.new(bytes:, content_type: CONTENT_TYPE, extension: "webp", width: image.width, height: image.height)
      end
    end

    # Reads chunk headers, never pixels, and wants more than one frame.
    def frames_alone?(bytes)
      return false unless bytes&.byteslice(0, 4) == "RIFF" && bytes.byteslice(8, 4) == "WEBP"

      position = 12
      types = []
      while position + 8 <= bytes.bytesize
        type, length = bytes.byteslice(position, 8).unpack("a4V")
        types << type
        position += 8 + length + (length % 2)
      end
      (types - CHUNKS).empty? && types.count("ANMF") > 1
    end
  end
end
