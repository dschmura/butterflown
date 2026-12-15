module StoredFiles
  module HotCell
    module Media
      # Reads a recording's format and streams in the media cell. See /docs/developer/stored-files.
      class Probe < ::HotCell::Client
        hotcell "media"
        operation "stored_files.media.probe"
      end
    end
  end
end
