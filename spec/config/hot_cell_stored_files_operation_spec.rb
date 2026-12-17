require "rails_helper"
require "hot_cell/server"

# The cell's side of the stored files operations, run in this process; exiftool's output is stubbed at the tool boundary.
RSpec.describe "The stored files operations" do
  include QpdfHelpers

  def operation_source = Rails.root.join("hotcell/operations/stored_files.rb").read

  def operation
    require Rails.root.join("hotcell/operations/stored_files.rb").to_s
    StoredFilesDetailsExiftool
  end

  def run_with_output(output)
    instance = operation.new
    allow(instance).to receive(:run_tool).and_return(HotCell::Operation::ToolResult.new(instance_double(Process::Status, success?: true, exitstatus: 0), output, ""))
    File.open(Rails.root.join("spec/fixtures/files/stored_files/details.jpg"), "rb") do |file|
      instance.perform([ instance_double(HotCell::Descriptor, fd_path: file.path, to_io: file) ], [])
    end
  end

  it "reads exactly the tags the app names" do
    cell_tags = operation_source[/TAGS = %w\[(.*?)\]/m, 1].split

    expect(cell_tags).to match_array(StoredFile::Details::TAGS)
  end

  it "answers unreadable input, not a crash, when exiftool prints an empty list" do
    expect { run_with_output("[]") }.to raise_error(HotCell::UnreadableInput)
  end

  it "answers the first object without its source path" do
    expect(run_with_output('[{"SourceFile": "/dev/fd/3", "File:ImageWidth": 5}]')).to eq("File:ImageWidth" => 5)
  end

  def header_of(name, **options)
    require Rails.root.join("hotcell/operations/stored_files.rb").to_s
    File.open(Rails.root.join("spec/fixtures/files/stored_files", name), "rb") do |file|
      StoredFilesImagesHeader.new.perform([ instance_double(HotCell::Descriptor, fd_path: file.path, to_io: file) ], [], **options)
    end
  end

  it "answers an image's size and whether it has alpha from its header" do
    expect(header_of("alpha.png")).to include(has_alpha: true)
    expect(header_of("gps.jpg")).to eq(width: 1600, height: 1200, has_alpha: false, pages: 1)
  end

  it "answers how many frames an animation has, and the size of one" do
    expect(header_of("two_frames.gif")).to include(height: 48, pages: 2)
  end

  it "answers unreadable input when asked with options" do
    expect { header_of("gps.jpg", access: "random") }.to raise_error(HotCell::UnreadableInput)
  end

  def pdf_operation
    require Rails.root.join("hotcell/operations/stored_files.rb").to_s
    StoredFilesPdfQpdf
  end

  def scripted_pdf
    qpdf("%PDF-1.7\n1 0 obj << /Type /Catalog /Pages 2 0 R /OpenAction 4 0 R >> endobj\n" \
         "2 0 obj << /Type /Pages /Kids [ 3 0 R ] /Count 1 >> endobj\n" \
         "3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [ 0 0 200 200 ] /Resources << >> >> endobj\n" \
         "4 0 obj << /S /JavaScript /JS (app.beep) >> endobj\ntrailer << /Size 5 /Root 1 0 R >>\n%%EOF\n")
  end

  def locked_pdf = qpdf("--encrypt", "secret", "owner", "256", "--", scripted_pdf)

  def perform_qpdf(inputs, outputs: 2, **options)
    sources = inputs.map { |bytes| Tempfile.create([ "input", ".pdf" ], binmode: true).tap { it.write(bytes) && it.flush && it.rewind } }
    results = Array.new(outputs) { Tempfile.create("output", binmode: true) }
    pdf_operation.new.perform(sources.map { File.open(it.path, "rb") }, results, **options)
    results.map { it.rewind && it.read }
  ensure
    [ *sources, *results ].each { |file| file.close && File.unlink(file.path) }
  end

  it "runs qpdf with exactly the arguments the app runs it with" do
    cell = pdf_operation

    expect([ cell::DECRYPT, cell::STRUCTURE, cell::REWRITE, cell::SUCCEEDED, cell.limits[:file_size] ])
      .to eq([ StoredFile::PdfCleaning::DECRYPT, StoredFile::PdfCleaning::STRUCTURE, StoredFile::PdfCleaning::REWRITE, StoredFile::PdfCleaning::SUCCEEDED, StoredFile::PdfCleaning::FILE_SIZE ])
  end

  def cell_ceiling
    configured = nil
    allow(HotCell).to receive(:limits) { |**options| configured = HotCell::Configuration.new(**options) }
    load Rails.root.join("hotcell/config.rb").to_s
    configured.limits
  end

  it "declares limits the cell's own ceiling leaves as they are, with room to copy in the largest PDF the app accepts" do
    limits = pdf_operation.limits

    expect(limits.clamped_to(cell_ceiling).to_h).to eq(limits.to_h)
    expect(limits[:file_size]).to be >= StoredFiles.config.pdf[:size]
  end

  it "keeps qpdf's open file limit at the 64 its input, outputs and libraries need" do
    expect(pdf_operation.limits[:open_files]).to eq(64)
  end

  it "opens a PDF into its decrypted bytes and its structure as JSON" do
    decrypted, structure = perform_qpdf([ scripted_pdf ], step: "open")

    expect(decrypted).to start_with("%PDF")
    expect(JSON.parse(structure)["qpdf"].last).to include("trailer")
  end

  it "rewrites a PDF from its structure and answers the rewritten file's structure" do
    decrypted, structure = perform_qpdf([ scripted_pdf ], step: "open")

    rewritten, checked = perform_qpdf([ decrypted, structure ], step: "rewrite")

    expect(rewritten).to start_with("%PDF")
    expect(JSON.parse(checked)["qpdf"].last).to include("trailer")
  end

  it "answers a PDF that needs a password as protected, so the app can tell it from a broken one" do
    expect { perform_qpdf([ locked_pdf ], step: "open") }.to raise_error(HotCell::UnreadableInput) { |error| expect(error.class.cause).to eq(HotCell::Codes::PROTECTED) }
  end

  it "answers unreadable input for a file that starts like a PDF but qpdf cannot read" do
    expect { perform_qpdf([ "%PDF-1.7\nnothing a reader could use" ], step: "open") }.to raise_error(HotCell::UnreadableInput)
  end

  it "refuses any option but a step it carries, so a client cannot choose qpdf's arguments" do
    [ {}, { step: "decrypt" }, { step: "--show-encryption" }, { step: "open", password: "secret" } ].each do |options|
      expect { perform_qpdf([ scripted_pdf ], **options) }.to raise_error(HotCell::UnreadableInput)
    end
  end

  describe "PDF cleaning with the cell on" do
    def qpdf_in_the_cell_run_here
      steps = []
      allow(StoredFiles::HotCell::Pdf::Qpdf).to receive(:enabled?).and_return(true)
      allow(StoredFiles::HotCell::Pdf::Qpdf).to receive(:perform_in_hotcell) do |inputs, outputs, payload|
        steps << payload.fetch(:step)
        pdf_operation.new.perform(inputs, outputs, **payload)
      end
      steps
    end

    def qpdf_in_the_cell_failing(error_class, code:, cause: nil)
      allow(StoredFiles::HotCell::Pdf::Qpdf).to receive(:enabled?).and_return(true)
      failure = HotCell::Failure.new(code:, cause:)
      allow(StoredFiles::HotCell::Pdf::Qpdf).to receive(:perform_in_hotcell).and_raise(HotCell::Failure::Exception.wrap(error_class.new(code), failure))
    end

    def qpdf_runs_in_the_app
      runs = []
      allow(Open3).to receive(:popen3).and_wrap_original do |original, *arguments, **options, &block|
        runs << arguments if arguments.first == "qpdf"
        original.call(*arguments, **options, &block)
      end
      runs
    end

    def refusal_of(bytes)
      StoredFile::PdfCleaning.clean(StringIO.new(bytes))
      nil
    rescue StoredFile::Cleaning::Refused => refused
      refused.reason
    end

    it "opens and rewrites the PDF with the cell's qpdf, and cuts its script in the app between the two" do
      pdf = scripted_pdf
      steps = qpdf_in_the_cell_run_here
      runs_here = qpdf_runs_in_the_app

      cleaned = StoredFile::PdfCleaning.clean(StringIO.new(pdf))

      expect(steps).to eq(%w[open rewrite])
      expect(runs_here).to be_empty
      expect(qpdf("--json-output=2", "--json-stream-data=none", pdf)).to include("/OpenAction")
      expect(qpdf("--json-output=2", "--json-stream-data=none", cleaned.bytes)).not_to include("/OpenAction", "/JavaScript")
    end

    it "refuses as locked a PDF the cell answers as protected" do
      qpdf_in_the_cell_failing(HotCell::PermanentFailure, code: "unreadable", cause: HotCell::Codes::PROTECTED)

      expect(refusal_of(scripted_pdf)).to eq(:locked)
    end

    it "refuses as not cleaned a PDF the cell cannot read" do
      qpdf_in_the_cell_failing(HotCell::PermanentFailure, code: "unreadable")

      expect(refusal_of(scripted_pdf)).to eq(:not_cleaned)
    end

    it "lets a cell that could not answer raise, so the job retries the file" do
      qpdf_in_the_cell_failing(HotCell::TransientFailure, code: "unavailable")

      expect { StoredFile::PdfCleaning.clean(StringIO.new(scripted_pdf)) }.to raise_error(HotCell::TransientFailure)
    end
  end

  def svg_operation
    require Rails.root.join("hotcell/operations/stored_files.rb").to_s
    StoredFilesSvgDraw
  end

  def sized_svg(width, height) = %(<svg xmlns="http://www.w3.org/2000/svg" width="#{width}" height="#{height}"><rect width="#{width}" height="#{height}" fill="blue"/></svg>)

  def drawn_in_operation(bytes, **options)
    Tempfile.create("input", binmode: true) do |input|
      Tempfile.create("output", binmode: true) do |output|
        input.write(bytes) && input.flush && input.rewind
        svg_operation.new.perform([ File.open(input.path, "rb") ], [ output ], **options)
        output.rewind && output.read
      end
    end
  end

  def svg_loader_open?
    Vips::Image.new_from_buffer(sized_svg(4, 4), "").avg.is_a?(Float)
  rescue Vips::Error
    false
  end

  it "draws an SVG to a PNG within the longest side, with no metadata" do
    png = drawn_in_operation(sized_svg(8192, 2048))
    drawn = Vips::Image.new_from_buffer(png, "")

    expect([ drawn.width, drawn.height ]).to eq([ 4096, 1024 ])
    expect(StoredFile::Cleaning.metadata_free?(png, "image/png")).to be true
  end

  it "answers a declared size over the pixel cap as too many pixels, so the app can tell it from a broken drawing" do
    side = Math.sqrt(StoredFiles.config.image.pixels).ceil + 1

    expect { drawn_in_operation(sized_svg(side, side)) }.to raise_error(HotCell::UnreadableInput) { |error| expect(error.class.cause).to eq("too_many_pixels") }
  end

  it "reads its input with the SVG loader alone, so a PNG is unreadable rather than drawn" do
    expect { drawn_in_operation(Vips::Image.black(4, 4).write_to_buffer(".png")) }.to raise_error(Vips::Error, /XML parse error/)
    expect(svg_operation.unreadable).to include(Vips::Error)
  end

  it "opens the SVG with libvips's SVG loader and never one that sniffs" do
    sniffing = %i[new_from_buffer new_from_file new_from_source]
    sniffing.each { allow(Vips::Image).to receive(it).and_call_original }

    drawn_in_operation(sized_svg(4, 4))

    sniffing.each { expect(Vips::Image).not_to have_received(it) }
  end

  it "answers an SVG over the size limit as unreadable without drawing it" do
    padded = sized_svg(4, 4).sub("<rect", "<!--#{"x" * StoredFiles.config.svg[:size]}--><rect")

    expect { drawn_in_operation(padded) }.to raise_error(HotCell::UnreadableInput, /size limit/)
  end

  it "answers unreadable input when asked with options" do
    expect { drawn_in_operation(sized_svg(4, 4), scale: 8) }.to raise_error(HotCell::UnreadableInput)
  end

  it "blocks the SVG loader again after a drawing and after a refusal, for the next request a worker serves" do
    drawn_in_operation(sized_svg(4, 4))
    after_drawing = svg_loader_open?
    expect { drawn_in_operation(sized_svg(20_000, 20_000)) }.to raise_error(HotCell::UnreadableInput)

    expect([ after_drawing, svg_loader_open? ]).to eq([ false, false ])
  end

  it "draws with the app's deadline, pixel cap, longest side and SVG size" do
    cell = svg_operation

    expect([ cell.limits[:deadline], cell::PIXELS, cell::LONGEST_SIDE, cell::SIZE ])
      .to eq([ StoredFile::SvgDrawing::DEADLINE, StoredFiles.config.image.pixels, StoredFiles.config.image.longest_side, StoredFiles.config.svg[:size] ])
  end

  it "declares SVG limits the cell's own ceiling leaves as they are, with room to write the largest image the app keeps" do
    limits = svg_operation.limits

    expect(limits.clamped_to(cell_ceiling).to_h).to eq(limits.to_h)
    expect(limits[:file_size]).to be >= StoredFiles.config.image[:size]
  end

  it "keeps the SVG drawing's open file limit at the 64 its input, output and libraries need" do
    expect(svg_operation.limits[:open_files]).to eq(64)
  end

  describe "SVG drawing with the cell on" do
    def svg_cell = StoredFiles::HotCell::Svg::Draw

    it "asks the cell for the operation the cell carries" do
      expect(svg_cell.operation).to eq(svg_operation.operation)
    end

    # The operation runs here on descriptors that check their access mode, and a refusal travels back as the worker answers it.
    def svg_drawn_in_the_cell_run_here
      payloads = []
      allow(svg_cell).to receive(:enabled?).and_return(true)
      allow(svg_cell).to receive(:perform_in_hotcell) do |inputs, outputs, payload = {}|
        payloads << payload
        svg_operation.new.perform(inputs.map { HotCell::Input.new(it) }, outputs.map { HotCell::Output.new(it) }, **payload)
      rescue HotCell::UnreadableInput => error
        raise HotCell::Failure::Exception.wrap(HotCell::PermanentFailure.new("unreadable"), HotCell::Failure.new(code: "unreadable", cause: error.class.cause))
      end
      payloads
    end

    def svg_cell_answering(bytes)
      allow(svg_cell).to receive(:enabled?).and_return(true)
      allow(svg_cell).to receive(:perform_in_hotcell) { |_inputs, outputs, *| outputs.first.write(bytes) && {} }
    end

    def svg_cell_failing(error_class, code:, cause: nil)
      allow(svg_cell).to receive(:enabled?).and_return(true)
      failure = HotCell::Failure.new(code:, cause:)
      allow(svg_cell).to receive(:perform_in_hotcell).and_raise(HotCell::Failure::Exception.wrap(error_class.new(code), failure))
    end

    def child_processes_started
      commands = []
      allow(Open3).to receive(:popen3).and_wrap_original do |original, *arguments, **options, &block|
        commands << arguments
        original.call(*arguments, **options, &block)
      end
      commands
    end

    def svg_refusal(source)
      StoredFile::SvgDrawing.draw(StringIO.new(source))
      nil
    rescue StoredFile::Cleaning::Refused => refused
      refused.reason
    end

    it "draws the SVG in the cell, with no options, and starts no child process" do
      payloads = svg_drawn_in_the_cell_run_here
      commands = child_processes_started

      cleaned = StoredFile::SvgDrawing.draw(StringIO.new(sized_svg(8192, 2048)))

      expect(payloads).to eq([ {} ])
      expect(commands).to be_empty
      expect(cleaned).to have_attributes(content_type: "image/png", extension: "png", width: 4096, height: 1024)
    end

    it "checks the SVG in the app before the cell sees it" do
      payloads = svg_drawn_in_the_cell_run_here

      expect(svg_refusal(%(<!DOCTYPE svg>#{sized_svg(4, 4)}))).to eq(:not_allowed)
      expect(payloads).to be_empty
    end

    it "refuses as too many pixels a declared size the cell answers is over the cap" do
      svg_drawn_in_the_cell_run_here
      side = Math.sqrt(StoredFiles.config.image.pixels).ceil + 1

      expect(svg_refusal(sized_svg(side, side))).to eq(:too_many_pixels)
    end

    it "keeps only a whole PNG with no metadata from the cell" do
      png = Vips::Image.black(4, 4).write_to_buffer(".png", strip: true)
      svg_cell_answering(png + "trailing")

      expect(svg_refusal(sized_svg(4, 4))).to eq(:not_cleaned)
    end

    it "refuses as too large a drawing the cell stopped at its deadline, or for its memory or file size" do
      reasons = [ [ HotCell::TransientFailure, HotCell::Codes::DEADLINE ], [ HotCell::PermanentFailure, HotCell::Codes::MEMORY ], [ HotCell::PermanentFailure, HotCell::Codes::FSIZE ] ].map do |error_class, cause|
        svg_cell_failing(error_class, code: HotCell::Codes::KILLED, cause:)
        svg_refusal(sized_svg(4, 4))
      end

      expect(reasons).to eq([ :too_large, :too_large, :too_large ])
    end

    {
      [ HotCell::TransientFailure, HotCell::Codes::DEADLINE ] => true,
      [ HotCell::PermanentFailure, HotCell::Codes::MEMORY ] => false,
      [ HotCell::PermanentFailure, HotCell::Codes::FSIZE ] => false
    }.each do |(error_class, cause), flagged|
      it "flags a drawing the cell stopped for #{cause} as a deadline refusal: #{flagged}" do
        svg_cell_failing(error_class, code: HotCell::Codes::KILLED, cause:)

        expect { StoredFile::SvgDrawing.draw(StringIO.new(sized_svg(4, 4))) }.to raise_error(StoredFile::Cleaning::Refused) { expect(it.deadline?).to be flagged }
      end
    end

    it "refuses as not cleaned an SVG the cell could not draw" do
      svg_cell_failing(HotCell::PermanentFailure, code: "unreadable")

      expect(svg_refusal(sized_svg(4, 4))).to eq(:not_cleaned)
    end

    it "lets a cell that could not answer raise, so the job retries the file" do
      svg_cell_failing(HotCell::TransientFailure, code: "unavailable")

      expect { StoredFile::SvgDrawing.draw(StringIO.new(sized_svg(4, 4))) }.to raise_error(HotCell::TransientFailure)
    end
  end
end
