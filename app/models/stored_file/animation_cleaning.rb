class StoredFile < ApplicationRecord
  # See /docs/developer/files-images.
  module AnimationCleaning
    SOURCE_TYPES = %w[image/gif image/webp].freeze
    CONTENT_TYPE = "image/webp"
    # What an animated WebP needs; EXIF, XMP, ICCP or a chunk we don't know refuses it.
    CHUNKS = %w[VP8X ANIM ANMF].freeze
    # Tiny frames pass the pixel cap, and the encoder's time grows faster than their number.
    FRAMES = 5_000

    module_function

    def frames_in(source) = SOURCE_TYPES.include?(Cleaning.sniffed_type(source)) ? Cleaning.header_of(source.path).pages : 1

    # Not turned upright: that would turn the whole strip of frames, not each one.
    def clean(source, pixels:, longest_side:)
      header = Cleaning.header_of(source.path)
      raise Cleaning::Refused.new(:too_many_frames) if header.pages > FRAMES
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
