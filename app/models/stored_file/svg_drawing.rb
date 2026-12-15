class StoredFile < ApplicationRecord
  module SvgDrawing
    Cleaned = StoredFile::Cleaning::Cleaned
    Refused = StoredFile::Cleaning::Refused
    SVG_NAMESPACES = [ nil, "http://www.w3.org/2000/svg" ].freeze
    # Never add NOENT or DTDLOAD.
    PARSING = Nokogiri::XML::ParseOptions::STRICT | Nokogiri::XML::ParseOptions::NONET
    ELEMENT_CAP = 20_000
    FILTER_PRIMITIVE_CAP = 16
    # A CSS url() not to a #fragment, any @import, and any escape, which could spell either.
    CSS_REFERENCE = /url\s*\(\s*(?!['"]?#)|@import|\\/i
    RASTERIZER = Rails.root.join("bin/svg-rasterize")
    DEADLINE = 10
    TOO_MANY_PIXELS = 3
    PNG_END = [ 0, "IEND", Zlib.crc32("IEND") ].pack("Na4N").freeze
    # Linux only: macOS refuses RLIMIT_AS.
    MEMORY = RUBY_PLATFORM.include?("linux") ? { rlimit_as: 4.gigabytes } : {}
    CELL_REFUSALS = { "too_many_pixels" => :too_many_pixels, ::HotCell::Codes::MEMORY => :too_large, ::HotCell::Codes::FSIZE => :too_large }.freeze

    module_function

    def draw(io, deadline: DEADLINE)
      source, = checked(io)
      return cleaned(drawn_in_cell(source)) if StoredFiles::HotCell::Svg::Draw.enabled?

      rasterized(source, deadline)
    end

    def suggested_alt(io)
      _, document = checked(io)
      parts = %w[title desc].filter_map { |name| document.root.elements.find { it.name == name }&.text&.squish.presence }
      parts.join(" — ").presence
    end

    # Undefined entities fail the strict parse, and declared ones need the DOCTYPE that is refused.
    def checked(io)
      limit = StoredFiles.config.svg[:size]
      source = io.read(limit + 1).to_s
      raise Refused.new(:too_large) if source.bytesize > limit

      document = Nokogiri::XML(source, nil, nil, PARSING)
      root = document.root
      raise Refused.new(:not_allowed) if document.errors.any?
      raise Refused.new(:not_allowed) unless root&.name == "svg" && SVG_NAMESPACES.include?(root.namespace&.href)
      raise Refused.new(:not_allowed) if document.internal_subset || document.xpath("//processing-instruction()").any?
      raise Refused.new(:not_allowed) if external_reference?(document)
      raise Refused.new(:too_large) if document.xpath("count(//*)") > ELEMENT_CAP
      raise Refused.new(:too_large) if document.xpath("count(//*[starts-with(local-name(), 'fe')])") > FILTER_PRIMITIVE_CAP

      [ source, document ]
    rescue Nokogiri::XML::SyntaxError
      raise Refused.new(:not_allowed)
    end

    # Refuse every external reference, whatever librsvg allows.
    def external_reference?(document)
      document.xpath("//@*").any? { |attribute| (attribute.name == "href" && !attribute.value.start_with?("#")) || attribute.value.match?(CSS_REFERENCE) } ||
        document.xpath("//*[local-name() = 'style']").any? { it.text.match?(CSS_REFERENCE) }
    end

    # Rails keeps libvips's SVG loader blocked here; the child opens it, with no environment, and dies with its group at the deadline.
    def rasterized(source, deadline)
      image = StoredFiles.config.image
      command = [ RbConfig.ruby, "--disable-gems", *load_path.flat_map { [ "-I", it ] }, RASTERIZER.to_s, image.pixels.to_s, image.longest_side.to_s, (deadline + 1).to_s ]
      Open3.popen3({}, *command, unsetenv_others: true, pgroup: true, rlimit_cpu: deadline.ceil * Etc.nprocessors, **MEMORY) do |stdin, stdout, stderr, waiter|
        writer = Thread.new { fed(stdin, source) }
        readers = [ stdout, stderr ].map { |stream| reader(stream) }
        finished = join_or_kill(waiter, deadline)
        writer.join
        raise Refused.new(:too_large, deadline: true) unless finished

        output, = readers.map(&:value)
        raise Refused.new(:too_many_pixels) if waiter.value.exitstatus == TOO_MANY_PIXELS

        cleaned(output)
      end
    end

    def drawn_in_cell(source)
      Dir.mktmpdir("svg") do |directory|
        input, output = %w[upload.svg drawn.png].map { File.join(directory, it) }
        File.binwrite(input, source)
        File.open(input, "rb") { |source_file| File.open(output, "wb") { StoredFiles::HotCell::Svg::Draw.perform_in_hotcell([ source_file ], [ it ]) } }
        File.binread(output)
      end
    rescue ::HotCell::PermanentFailure, ::HotCell::TransientFailure => error
      cause = error.try(:hot_cell_failure)&.cause
      raise Refused.new(:too_large, deadline: true) if cause == ::HotCell::Codes::DEADLINE

      reason = CELL_REFUSALS.fetch(cause) { :not_cleaned if error.is_a?(::HotCell::PermanentFailure) }
      raise reason ? Refused.new(reason) : error
    end

    # A refusal or a killed thread leaves popen3 to close the streams under the readers; that is expected, not reported.
    def reader(stream)
      Thread.new do
        Thread.current.report_on_exception = false
        stream.binmode.read
      end
    end

    # A child that dies before reading it all closes the pipe; its exit status says why.
    def fed(stdin, source)
      stdin.binmode.write(source)
    rescue Errno::EPIPE
      nil
    ensure
      stdin.close
    end

    # Killed with its group at the deadline, or when this thread is killed first, as it is when the app shuts down.
    def join_or_kill(waiter, deadline)
      finished = waiter.join(deadline)
    ensure
      stop(waiter) unless finished
    end

    def stop(waiter)
      Process.kill("KILL", -waiter.pid)
    rescue Errno::ESRCH
      nil
    end

    # Output from a child or the cell that failed or crashed is no whole PNG, so this refuses it as well.
    def cleaned(bytes)
      raise Refused.new(:not_cleaned) unless whole_png?(bytes) && StoredFile::Cleaning.metadata_free?(bytes, "image/png")

      drawn = Vips::Image.new_from_buffer(bytes, "")
      Cleaned.new(bytes:, content_type: "image/png", extension: "png", width: drawn.width, height: drawn.height)
    end

    # Nothing the child writes is trusted: one IHDR within the longest side first, and the first IEND as the last bytes.
    def whole_png?(bytes)
      side = StoredFiles.config.image.longest_side
      width, height = bytes.byteslice(16, 8)&.unpack("NN")
      return false unless bytes.byteslice(12, 4) == "IHDR" && width&.between?(1, side) && height&.between?(1, side)

      position = 8
      position += 12 + bytes.byteslice(position, 4).unpack1("N") until position + 12 > bytes.bytesize || bytes.byteslice(position + 4, 4) == "IEND"
      bytes.byteslice(position..) == PNG_END
    end

    def load_path(name = "ruby-vips", seen = Set.new)
      spec = Gem.loaded_specs[name]
      return [] unless spec && seen.add?(name)

      spec.full_require_paths + spec.runtime_dependencies.flat_map { load_path(it.name, seen) }
    end

    private_class_method :checked, :external_reference?, :rasterized, :drawn_in_cell, :reader, :fed, :join_or_kill, :stop, :cleaned, :whole_png?, :load_path
  end
end
