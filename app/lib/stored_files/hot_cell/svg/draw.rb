module StoredFiles
  module HotCell
    module Svg
      # The cell's drawing of an SVG StoredFile::SvgDrawing has already checked. See /docs/developer/stored-files.
      class Draw < ::HotCell::Client
        hotcell "active_storage"
        operation "stored_files.svg.draw"
      end
    end
  end
end
