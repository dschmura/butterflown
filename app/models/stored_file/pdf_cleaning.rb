class StoredFile < ApplicationRecord
  # Rewrites an uploaded PDF without encryption, scripts, attachments, forms' XFA or metadata. See /docs/developer/stored-files.
  module PdfCleaning
    CONTENT_TYPE = "application/pdf"
    QPDF = "qpdf"
    DEADLINE = 30
    # The same as the cell's, in hotcell/operations/stored_files.rb: a small PDF can hold a structure of gigabytes.
    FILE_SIZE = 64 * 1024**2
    # qpdf exits 3 when it succeeded with warnings, which a repaired cross-reference table gives.
    SUCCEEDED = [ 0, 3 ].freeze
    Refused = StoredFile::Cleaning::Refused
    DROPPED_KEYS = %w[/AA /OpenAction /OnInstantiate /JavaScript /JS /EmbeddedFiles /EF /XFA /Metadata].freeze
    DROPPED_ACTIONS = %w[/JavaScript /Launch /SubmitForm /ImportData].freeze
    DROPPED_TRAILER_KEYS = %w[/Info /Encrypt].freeze
    DECRYPT = %w[--decrypt --remove-restrictions].freeze
    STRUCTURE = %w[--json-output=2 --json-stream-data=none].freeze
    REWRITE = %w[--object-streams=generate --linearize].freeze
    # A sentinel told apart by identity, so nothing a PDF holds can equal it.
    CUT = Object.new.freeze

    module_function

    def clean(io)
      Tempfile.create([ "upload", ".pdf" ], binmode: true) do |source|
        IO.copy_stream(io, source)
        source.flush
        raise Refused.new(:not_allowed) unless sniffed_type(source) == CONTENT_TYPE

        StoredFile::Cleaning::Cleaned.new(bytes: rewritten(source.path), content_type: CONTENT_TYPE, extension: "pdf", width: nil, height: nil)
      end
    rescue Refused, ::HotCell::TransientFailure
      raise
    # A hostile structure breaks the JSON walk in ways no list names, so any error refuses the file now, never leaving it stuck.
    rescue StandardError => error
      Rails.logger.warn("StoredFile PDF was not cleaned: #{error.class}")
      Rails.error.report(error, handled: true)
      raise Refused.new(:not_cleaned)
    end

    # qpdf has no option that drops scripts or attachments, so they are cut from its JSON and the file rewritten from that.
    def rewritten(source)
      Dir.mktmpdir("pdf") do |directory|
        decrypted, structure, scrubbed_json, cleaned, checked = %w[decrypted.pdf structure.json scrubbed.json cleaned.pdf checked.json].map { File.join(directory, it) }
        step("open", [ source ], [ decrypted, structure ])
        File.write(scrubbed_json, JSON.generate(scrubbed(JSON.parse(File.read(structure)))))
        step("rewrite", [ decrypted, scrubbed_json ], [ cleaned, checked ])
        raise Refused.new(:not_cleaned) unless cleaned?(JSON.parse(File.read(checked)))

        File.binread(cleaned)
      end
    end

    # In the Hot Cell when it is on, here otherwise; the cell runs the same two steps with the same arguments.
    def step(name, inputs, outputs)
      return step_in_cell(name, inputs, outputs) if StoredFiles::HotCell::Pdf::Qpdf.enabled?

      name == "open" ? decrypt(*inputs, *outputs) : rewrite(*inputs, *outputs)
    end

    def step_in_cell(name, inputs, outputs)
      files = inputs.map { File.open(it, "rb") } + outputs.map { File.open(it, "wb") }
      StoredFiles::HotCell::Pdf::Qpdf.perform_in_hotcell(files.first(inputs.size), files.last(outputs.size), { step: name })
    rescue ::HotCell::PermanentFailure => error
      raise Refused.new(:locked) if error.try(:hot_cell_failure)&.cause == ::HotCell::Codes::PROTECTED

      raise
    ensure
      files&.each(&:close)
    end

    def decrypt(source, decrypted, structure)
      raise Refused.new(:locked) if locked?(source)

      qpdf!(*DECRYPT, source, decrypted)
      qpdf!(*STRUCTURE, decrypted, structure)
    end

    def rewrite(decrypted, scrubbed_json, cleaned, checked)
      qpdf!(decrypted, "--update-from-json=#{scrubbed_json}", *REWRITE, cleaned)
      qpdf!(*STRUCTURE, cleaned, checked)
    end

    # qpdf exits 0 from --requires-password only when a password it was not given is needed to open the file.
    def locked?(source)
      _, status = run_qpdf("--requires-password", source)
      status&.zero?
    end

    # Objects that are a dropped action or attachment lose every reference to them, so qpdf leaves them out when it writes.
    def scrubbed(json)
      objects = json.fetch("qpdf").last
      gone = objects.filter_map { |key, object| key.delete_prefix("obj:") if dropped?(object["value"]) }.to_set
      objects.each_value do |object|
        object["value"] = without(object["value"], gone).then { it.equal?(CUT) ? nil : it } if object.key?("value")
        object["stream"]["dict"] = without(object["stream"]["dict"], gone) if object.key?("stream")
      end
      objects.fetch("trailer").fetch("value").except!(*DROPPED_TRAILER_KEYS)
      json
    end

    # Only what was cut is left out; a null or false in the PDF is a value and stays.
    def without(value, gone)
      case value
      when Hash then dropped?(value) ? CUT : value.except(*DROPPED_KEYS).transform_values { without(it, gone) }.reject { |_, inner| inner.equal?(CUT) }
      when Array then value.map { without(it, gone) }.reject { it.equal?(CUT) }
      when String then gone.include?(value) || dropped?(value) ? CUT : value
      else value
      end
    end

    # An action's name can be an object of its own, which its action only refers to.
    def dropped?(value)
      DROPPED_ACTIONS.include?(value) || (value.is_a?(Hash) && (DROPPED_ACTIONS.include?(value["/S"]) || value["/Subtype"] == "/FileAttachment"))
    end

    # The rewritten file, read back: nothing it should have dropped may be left anywhere in it.
    def cleaned?(json)
      objects = json.fetch("qpdf").last
      trailer = objects.dig("trailer", "value")
      trailer.is_a?(Hash) && !trailer.keys.intersect?(DROPPED_TRAILER_KEYS) &&
        objects.values.none? { |object| dangerous?(object["value"]) || dangerous?(object.dig("stream", "dict")) }
    end

    def dangerous?(value)
      case value
      when Hash then dropped?(value) || value.keys.intersect?(DROPPED_KEYS) || value.values.any? { dangerous?(it) }
      when Array then value.any? { dangerous?(it) }
      else dropped?(value)
      end
    end

    def qpdf!(*arguments)
      output, status = run_qpdf(*arguments)
      raise Refused.new(:not_cleaned) unless SUCCEEDED.include?(status)

      output
    end

    # Killed at the deadline and its output discarded, as Details runs exiftool; stderr is read and dropped.
    def run_qpdf(*arguments)
      Open3.popen3(ENV.slice("PATH"), QPDF, *arguments, unsetenv_others: true, rlimit_fsize: FILE_SIZE) do |stdin, stdout, stderr, waiter|
        stdin.close
        readers = [ stdout, stderr ].map { |stream| Thread.new { stream.read } }
        finished = waiter.join(DEADLINE)
        Process.kill("KILL", waiter.pid) unless finished
        waiter.join
        output, = readers.map(&:value)
        [ output, waiter.value.exitstatus ] if finished
      end
    end

    # What the bytes are, whatever they were named, as the image cleaner sniffs them.
    def sniffed_type(source)
      source.rewind
      Marcel::MimeType.for(source)
    end

    private_class_method :rewritten, :step, :step_in_cell, :decrypt, :rewrite, :locked?, :scrubbed, :without, :dropped?, :cleaned?, :dangerous?, :qpdf!, :run_qpdf, :sniffed_type
  end
end
