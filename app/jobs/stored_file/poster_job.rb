class StoredFile::PosterJob < ApplicationJob
  # A frame of a cleaned video is the video worker's to read, beside the video it belongs to. See /docs/developer/stored-files.
  queue_as :stored_files_video

  def perform(stored_file) = stored_file.remake_poster
end
