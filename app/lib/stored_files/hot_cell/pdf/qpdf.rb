module StoredFiles
  module HotCell
    module Pdf
      # The cell's qpdf, for the steps StoredFile::PdfCleaning names. See /docs/developer/stored-files.
      class Qpdf < ::HotCell::Client
        hotcell "active_storage"
        operation "stored_files.pdf.qpdf"
      end
    end
  end
end
