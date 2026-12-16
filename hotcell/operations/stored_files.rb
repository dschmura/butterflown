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

# From the header alone: alpha, so cleaning keeps a photo without it as JPEG, and pages, so an animation is known.
class StoredFilesImagesHeader < ActiveStorage::HotCell::Server::VipsOperation
  operation "stored_files.images.header"

  limits deadline: 10, memory: 1024 * 1024**2, file_size: 1024**2, open_files: 64

  def perform(inputs, _outputs, **options)
    source, = inputs
    raise ::HotCell::UnreadableInput, "this operation takes no options" unless options.empty?

    image = ::Vips::Image.new_from_file(source.fd_path, access: :sequential)
    { width: image.width, height: image.height, has_alpha: image.has_alpha?, pages: image.get_typeof("n-pages").zero? ? 1 : image.get("n-pages") }
  end
end

# Draws an SVG the app has already checked to a PNG, the steps bin/svg-rasterize takes with the cell off.
class StoredFilesSvgDraw < ActiveStorage::HotCell::Server::VipsOperation
  operation "stored_files.svg.draw"

  # A canvas-wide 4096 px blur drew within 1 GB of RLIMIT_DATA here; file_size holds the PNG to the largest image kept.
  limits deadline: 10, memory: 1536 * 1024**2, file_size: 20 * 1024**2, open_files: 64

  SIZE = 1024**2
  PIXELS = 100_000_000
  LONGEST_SIDE = 4096
  # The cell blocks libvips's untrusted loaders, SVG's among them; only the buffer loader opens, and only while drawing.
  LOADER = "VipsForeignLoadSvgBuffer"

  class TooManyPixels < ::HotCell::UnreadableInput
    def self.cause = "too_many_pixels"
  end

  def perform(inputs, outputs, **options)
    raise ::HotCell::UnreadableInput, "this operation takes no options" unless options.empty?

    source = inputs.first.to_io.read(SIZE + 1).to_s
    raise ::HotCell::UnreadableInput, "the SVG is over its size limit" if source.bytesize > SIZE

    outputs.first.to_io.write(drawn(source))
    {}
  end

  private
    def drawn(source)
      ::Vips.block(LOADER, false)
      header = ::Vips::Image.svgload_buffer(source)
      raise TooManyPixels, "the SVG declares more pixels than the cap" if header.width * header.height > PIXELS

      scale = [ 1.0, LONGEST_SIDE.to_f / [ header.width, header.height ].max ].min
      ::Vips::Image.svgload_buffer(source, scale:).write_to_buffer(".png", strip: true)
    ensure
      ::Vips.block(LOADER, true)
    end
end

# qpdf's two steps of PDF cleaning; the app cuts scripts from the JSON between them, so that logic lives once, in StoredFile::PdfCleaning.
class StoredFilesPdfQpdf < ::HotCell::Operation
  operation "stored_files.pdf.qpdf"

  limits deadline: 20, memory: 1024 * 1024**2, file_size: 64 * 1024**2, open_files: 64

  # The app's own qpdf arguments, kept equal by spec/config/hot_cell_stored_files_operation_spec.rb.
  DECRYPT = %w[--decrypt --remove-restrictions].freeze
  STRUCTURE = %w[--json-output=2 --json-stream-data=none].freeze
  REWRITE = %w[--object-streams=generate --linearize].freeze
  SUCCEEDED = [ 0, 3 ].freeze
  # qpdf's AppArmor profile on Ubuntu opens only files named .pdf or .json, so every file here is named so.
  FILES = { "open" => [ %w[upload.pdf], %w[decrypted.pdf structure.json] ],
            "rewrite" => [ %w[decrypted.pdf scrubbed.json], %w[cleaned.pdf checked.json] ] }.freeze

  class Locked < ::HotCell::UnreadableInput
    def self.cause = ::HotCell::Codes::PROTECTED
  end

  def perform(inputs, outputs, **options)
    step = options[:step] if options.keys == [ :step ]
    raise ::HotCell::UnreadableInput, "the only option is a step: #{FILES.keys.join(" or ")}" unless FILES.key?(step)

    Dir.mktmpdir("qpdf") do |directory|
      sources, results = FILES.fetch(step).map { |names| names.map { File.join(directory, it) } }
      inputs.zip(sources) { |input, path| IO.copy_stream(input.to_io, path, nil, 0) }
      step == "open" ? decrypt(*sources, *results) : rewrite(*sources, *results)
      outputs.zip(results) { |output, path| IO.copy_stream(path, output.to_io) }
    end
    {}
  end

  private
    def decrypt(upload, decrypted, structure)
      raise Locked, "the PDF needs a password to open" if qpdf("--requires-password", upload).zero?

      qpdf!(*DECRYPT, upload, decrypted)
      qpdf!(*STRUCTURE, decrypted, structure)
    end

    def rewrite(decrypted, scrubbed_json, cleaned, checked)
      qpdf!(decrypted, "--update-from-json=#{scrubbed_json}", *REWRITE, cleaned)
      qpdf!(*STRUCTURE, cleaned, checked)
    end

    def qpdf!(*arguments)
      status = qpdf(*arguments)
      raise ::HotCell::UnreadableInput, "qpdf exited #{status}" unless SUCCEEDED.include?(status)
    end

    def qpdf(*arguments) = run_tool("qpdf", *arguments).status.exitstatus
end
