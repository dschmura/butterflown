module StoredFiles
  module HotCell
    module Details
      # The cell's exiftool, asked for the tags StoredFile::Details names. See /docs/developer/hot-cell.
      class Exiftool < ::HotCell::Client
        hotcell "active_storage"
        operation "stored_files.details.exiftool"
      end
    end
  end
end
