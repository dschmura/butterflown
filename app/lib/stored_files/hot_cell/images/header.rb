module StoredFiles
  module HotCell
    module Images
      # The cell's header read, with the alpha its analyzer leaves out. See /docs/developer/hot-cell.
      class Header < ::HotCell::Client
        hotcell "active_storage"
        operation "stored_files.images.header"
      end
    end
  end
end
