module StoredFiles
  module HotCell
    module Media
      # Reads what cleaning must have taken out of a recording, in the media cell. See /docs/developer/stored-files.
      class Leftovers < ::HotCell::Client
        hotcell "media"
        operation "stored_files.media.leftovers"
      end
    end
  end
end
