require "vips"

# A small JPEG carrying the GPS position a phone would embed, for specs that check it is stripped.
module PhotoHelpers
  def jpeg_with_location
    tagged = Vips::Image.black(16, 16, bands: 3).mutate do |image|
      image.set_type!(GObject::GSTR_TYPE, "exif-ifd3-GPSLatitudeRef", "N")
      image.set_type!(GObject::GSTR_TYPE, "exif-ifd3-GPSLatitude", "42/1 16/1 0/1")
    end
    tagged.jpegsave_buffer
  end

  def embedded_location?(bytes) = Vips::Image.new_from_buffer(bytes, "").get_fields.any? { |field| field.include?("GPS") }

  def photo_on(memory, by:, alt_text: "The cast on stage, bowing", **attrs)
    resource = MemoryResource.new(memory: memory, contributor: by, kind: "photo", alt_text: alt_text, **attrs)
    resource.photo.attach(io: StringIO.new(jpeg_with_location), filename: "stage.jpg", content_type: "image/jpeg")
    resource.save!
    resource
  end
end

RSpec.configure do |config|
  config.include PhotoHelpers, :photos
end
