# frozen_string_literal: true

# VipsOperation comes with the image operations active_storage.rb loads.
require_relative "active_storage"

# The cell owns which tags exiftool reads, and spec/config/hot_cell_stored_files_operation_spec.rb keeps the app's list equal to it.
class StoredFilesDetailsExiftool < ::HotCell::Operation
  operation "stored_files.details.exiftool"

  limits deadline: 10, memory: 1024 * 1024**2, file_size: 1024**2, open_files: 64

  TAGS = %w[
    DateTimeOriginal CreateDate GPSLatitude GPSLongitude Orientation Headline ObjectName Title Caption-Abstract ImageDescription
    Description Keywords Subject AltTextAccessibility Artist Creator By-line Copyright CopyrightNotice Rights Location Sub-location
    Event ImageWidth ImageHeight OffsetTimeOriginal OffsetTimeDigitized OffsetTime MIMEType
  ].freeze

  def perform(inputs, _outputs, **options)
    source, = inputs
    raise ::HotCell::UnreadableInput, "this operation takes no options" unless options.empty?

    result = run_tool("exiftool", "-j", "-n", "-G1", *TAGS.map { |tag| "-#{tag}" }, source.fd_path, pass: [ source.to_io ])
    raise ::HotCell::UnreadableInput, "exiftool exited #{result.status.exitstatus}" unless result.ok?

    tags = JSON.parse(result.out).first
    raise ::HotCell::UnreadableInput, "exiftool answered no object" unless tags.is_a?(Hash)

    tags.except("SourceFile")
  rescue JSON::ParserError
    raise ::HotCell::UnreadableInput, "exiftool said something that is not JSON"
  end
end

# Width, height and alpha from the header alone, so cleaning keeps a photo without alpha as JPEG.
class StoredFilesImagesHeader < ActiveStorage::HotCell::Server::VipsOperation
  operation "stored_files.images.header"

  limits deadline: 10, memory: 1024 * 1024**2, file_size: 1024**2, open_files: 64

  def perform(inputs, _outputs, **options)
    source, = inputs
    raise ::HotCell::UnreadableInput, "this operation takes no options" unless options.empty?

    image = ::Vips::Image.new_from_file(source.fd_path, access: :sequential)
    { width: image.width, height: image.height, has_alpha: image.has_alpha? }
  end
end
