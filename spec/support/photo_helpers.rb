require "vips"

# Small images carrying the GPS position a phone would embed, at a synthetic 0°N 0°E in the ocean, for specs
# that check it never reaches storage.
module PhotoHelpers
  def jpeg_with_location = with_location(Vips::Image.black(16, 16, bands: 3)).jpegsave_buffer

  def png_with_location = with_location(Vips::Image.black(16, 16, bands: 3)).pngsave_buffer

  # An iPhone's own format, HEVC in a HEIF container, carrying the same synthetic location. A file, since
  # libvips builds in CI decode HEVC but can't encode it.
  def heic_with_location = Rails.root.join("spec/fixtures/files/heic_with_location.heic").binread

  def embedded_location?(bytes) = Vips::Image.new_from_buffer(bytes, "").get_fields.any? { |field| field.include?("GPS") }

  # Whether each still has its row and its file.
  def stored?(*blobs) = blobs.map { |blob| ActiveStorage::Blob.exists?(blob.id) && blob.service.exist?(blob.key) }

  def photo_described(memory, description) = memory.resources.reload.find { |part| part.alt_text == description }

  # A memory of the community's with a photo for each description, in that order.
  def memory_with(*descriptions, community:, author:)
    community_memory(community, author).tap { |memory| descriptions.each { |description| photo_on(memory, by: author, alt_text: description) } }
  end

  def photo_on(memory, by:, alt_text: "The cast on stage, bowing", bytes: jpeg_with_location, filename: "stage.jpg", content_type: "image/jpeg", **attrs)
    resource = MemoryResource.new(memory: memory, contributor: by, kind: "photo", alt_text: alt_text, **attrs)
    resource.photo.attach(io: StringIO.new(bytes), filename: filename, content_type: content_type)
    resource.save!
    resource
  end

  # A few dozen bytes that declare a width and height in their header and hold almost no pixels, for the
  # pixel limit: built byte by byte, so no libvips is needed to make one.
  def png_declaring(width, height)
    chunk = ->(type, data) { [ data.bytesize ].pack("N") + type + data + [ Zlib.crc32(type + data) ].pack("N") }
    # IHDR: width, height, 8-bit grayscale, standard compression, filter and no interlace. The IDAT holds one
    # filter byte, enough for libvips to load the header; it never needs the rows the header promises.
    "\x89PNG\r\n\x1A\n".b + chunk.("IHDR", [ width, height, 8, 0, 0, 0, 0 ].pack("NNCCCCC")) +
      chunk.("IDAT", Zlib::Deflate.deflate("\x00")) + chunk.("IEND", "")
  end

  private

  def with_location(image)
    image.mutate do |tagged|
      tagged.set_type!(GObject::GSTR_TYPE, "exif-ifd3-GPSLatitudeRef", "N")
      tagged.set_type!(GObject::GSTR_TYPE, "exif-ifd3-GPSLatitude", "0/1 0/1 0/1")
      tagged.set_type!(GObject::GSTR_TYPE, "exif-ifd3-GPSLongitudeRef", "E")
      tagged.set_type!(GObject::GSTR_TYPE, "exif-ifd3-GPSLongitude", "0/1 0/1 0/1")
    end
  end
end

RSpec.configure do |config|
  config.include PhotoHelpers, :photos
end
