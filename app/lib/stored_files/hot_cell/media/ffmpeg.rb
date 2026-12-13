module StoredFiles
  module HotCell
    module Media
      # Cleans a recording with ffmpeg in the media cell. See /docs/developer/stored-files.
      class Ffmpeg < ::HotCell::Client
        hotcell "media"
        operation "stored_files.media.ffmpeg"
      end
    end
  end
end
