class StoredFile < ApplicationRecord
  # Makes an uploaded image upright, sRGB and free of metadata before anything keeps it. See /docs/developer/stored-files.
  module Cleaning
    # APP1 holds EXIF and XMP, APP13 holds IPTC: neither may survive cleaning.
    JPEG_METADATA_SEGMENTS = [ 0xE1, 0xED ].freeze
    START_OF_SCAN = 0xDA
    PNG_SIGNATURE = "\x89PNG\r\n\x1A\n".b.freeze
    PNG_METADATA_CHUNKS = %w[eXIf tEXt zTXt iTXt].freeze

    class Refused < StandardError
      attr_reader :reason

      def initialize(reason, deadline: false)
        @reason = reason
        @deadline = deadline
        super(reason.to_s)
      end

      def deadline? = @deadline
    end

    # Carries its content as bytes or as a file at path, never both; a file is the caller's to discard once stored.
    Cleaned = Data.define(:bytes, :path, :content_type, :extension, :width, :height) do
      def initialize(content_type:, extension:, width:, height:, bytes: nil, path: nil)
        raise ArgumentError, "a cleaned file carries bytes or a path, not both and not neither" unless bytes.nil? ^ path.nil?

        super
      end

      def size = path ? File.size(path) : bytes.bytesize

      def reading(&) = path ? File.open(path, "rb", &) : yield(StringIO.new(bytes))

      def discard = (FileUtils.rm_f(path) if path)
    end
    Header = Data.define(:width, :height, :alpha, :pages)
    FORMATS = { true => [ "png", "image/png" ], false => [ "jpg", "image/jpeg" ] }.freeze
    # Only vips strips with `strip: true`; under any other processor an upload is refused, not stored raw.
    STRIPPING_TRANSFORMERS = %w[ActiveStorage::Transformers::Vips ActiveStorage::HotCell::Client::Transformers::Image::Vips].freeze
    HOT_CELL_TRANSFORMER = "ActiveStorage::HotCell::Client::Transformers::Image::Vips"
    # Not HotCell::TransientFailure: a cell restarting is not the file's fault, so the job retries it.
    FAILURES = %w[Vips::Error ImageProcessing::Error HotCell::PermanentFailure].freeze

    module_function

    # Upright, sRGB, first frame only and no longer than the configured side, as a PNG when it has alpha and a JPEG
    # when it hasn't. Goes through Active Storage's transformer, with `strip: true` dropping what the file carried.
    def clean_image(io, pixels: StoredFiles.config.image.pixels, longest_side: StoredFiles.config.image.longest_side)
      raise Refused.new(:not_cleaned) unless STRIPPING_TRANSFORMERS.include?(ActiveStorage.variant_transformer&.name)

      Tempfile.create("upload", binmode: true) do |source|
        IO.copy_stream(io, source)
        source.flush
        content_type = sniffed_type(source)
        raise Refused.new(:not_allowed) unless ApplicationRecord::IMAGE_CONTENT_TYPES.include?(content_type)

        header = header_of(source.path)
        raise Refused.new(:too_many_pixels) if header.width * header.height > pixels

        transform(source, header.alpha, longest_side)
      end
    rescue *FAILURES.filter_map(&:safe_constantize)
      raise Refused.new(:not_cleaned)
    end

    def transform(source, alpha, side)
      extension, content_type = FORMATS.fetch(alpha)
      source.rewind
      transformer = ActiveStorage.variant_transformer.new(colourspace: :srgb, resize_to_limit: [ side, side ], loader: { n: 1 }, saver: { strip: true })
      transformer.transform(source, format: extension) do |output|
        bytes = output.read
        raise Refused.new(:not_cleaned) unless metadata_free?(bytes, content_type)

        image = Vips::Image.new_from_buffer(bytes, "")
        Cleaned.new(bytes:, content_type:, extension:, width: image.width, height: image.height)
      end
    end

    # For a holder refusing a non-image before it takes the upload: SVG and PDF are not images here.
    def image_bytes?(source) = ApplicationRecord::IMAGE_CONTENT_TYPES.include?(sniffed_type(source))

    # What the bytes are, whatever they were named: the name is never given to Marcel, which would fall back to it.
    def sniffed_type(source)
      source.rewind
      Marcel::MimeType.for(source)
    end

    # From the header alone: in the Hot Cell when it is on, here otherwise. A cell older than pages answers none, so its image is a still.
    def header_of(path)
      if ActiveStorage.variant_transformer.name == HOT_CELL_TRANSFORMER
        measured = File.open(path, "rb") { |file| StoredFiles::HotCell::Images::Header.perform_in_hotcell([ file ], []) }
        width, height, alpha, pages = measured.to_h.transform_keys(&:to_sym).values_at(:width, :height, :has_alpha, :pages) if measured.respond_to?(:to_h)
        width, height = [ width, height ].map { |side| Integer(side, exception: false) }
        raise Refused.new(:not_cleaned) unless width&.positive? && height&.positive? && [ true, false ].include?(alpha)

        Header.new(width:, height:, alpha:, pages: Integer(pages, exception: false) || 1)
      else
        image = Vips::Image.new_from_file(path, access: :sequential)
        Header.new(width: image.width, height: image.height, alpha: image.has_alpha?, pages: image.get_typeof("n-pages").zero? ? 1 : image.get("n-pages"))
      end
    end

    # Reads segment and chunk headers, never pixels, so checking decodes nothing.
    def metadata_free?(bytes, content_type)
      case content_type
      when "image/jpeg" then jpeg_metadata_free?(bytes)
      when "image/png" then png_metadata_free?(bytes)
      else false
      end
    end

    def jpeg_metadata_free?(bytes)
      return false unless bytes&.byteslice(0, 2)&.bytes == [ 0xFF, 0xD8 ]

      position = 2
      while position + 4 <= bytes.bytesize
        return false unless bytes.getbyte(position) == 0xFF

        marker = bytes.getbyte(position + 1)
        return true if marker == START_OF_SCAN
        return false if JPEG_METADATA_SEGMENTS.include?(marker)

        position += 2 + bytes.byteslice(position + 2, 2).unpack1("n")
      end
      false
    end

    def png_metadata_free?(bytes)
      return false unless bytes&.byteslice(0, 8)&.b == PNG_SIGNATURE

      position = 8
      while position + 8 <= bytes.bytesize
        length, type = bytes.byteslice(position, 8).unpack("Na4")
        data = bytes.byteslice(position + 8, length)
        return false if PNG_METADATA_CHUNKS.include?(type) || (type == "iCCP" && !srgb_profile?(data))
        return true if type == "IEND"

        position += 12 + length
      end
      false
    end

    # The chunk is a name, a null, a method byte, then the deflated profile, whose description, in ASCII or UTF-16, names it.
    def srgb_profile?(chunk)
      compressed = chunk.byteslice((chunk.index("\0".b) || 0) + 2..)
      return false unless compressed

      profile = Zlib::Inflate.inflate(compressed)
      profile.include?("sRGB") || profile.include?("\0s\0R\0G\0B".b)
    rescue Zlib::Error
      false
    end

    private_class_method :transform, :jpeg_metadata_free?, :png_metadata_free?, :srgb_profile?
  end
end
