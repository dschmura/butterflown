# frozen_string_literal: true

# qpdf run on a PDF's bytes, for the specs that build PDFs and read back what cleaning made of them.
module QpdfHelpers
  def qpdf(*arguments, input)
    Tempfile.create([ "input", ".pdf" ], binmode: true) do |file|
      file.write(input)
      file.flush
      output, errors, status = Open3.capture3("qpdf", *arguments, file.path, "-", binmode: true)
      raise "qpdf exited #{status.exitstatus}: #{errors}" unless [ 0, 3 ].include?(status.exitstatus)

      output
    end
  end

  # One blank page, with an author in its /Info for cleaning to drop, and the same bytes on every call.
  def sample_pdf
    qpdf("--deterministic-id", "%PDF-1.7\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n2 0 obj << /Type /Pages /Kids [ 3 0 R ] /Count 1 >> endobj\n" \
         "3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [ 0 0 200 200 ] /Resources << >> >> endobj\n" \
         "4 0 obj << /Author (A. Writer) >> endobj\ntrailer << /Size 5 /Root 1 0 R /Info 4 0 R >>\n%%EOF\n")
  end

  def sample_pdf_with_password = qpdf("--encrypt", "reader", "owner", "256", "--", sample_pdf)

  def pdf_trailer(bytes) = JSON.parse(qpdf("--json-output=2", "--json-stream-data=none", bytes))["qpdf"].last.dig("trailer", "value")

  def qpdf_status(*arguments, input)
    Tempfile.create([ "input", ".pdf" ], binmode: true) do |file|
      file.write(input)
      file.flush
      Open3.capture2("qpdf", *arguments, file.path, binmode: true, err: File::NULL).last.exitstatus
    end
  end
end
