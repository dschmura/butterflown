class StoredFile < ApplicationRecord
  # A video's poster: a frame of the cleaned video, stored as a child image that the image path cleans like any upload.
  # See /docs/developer/stored-files.
  module Poster
    # A second in, past a fade from black; a video shorter than that gives its first frame.
    SEEK = 1
    STORED_AS = { filename: "upload", content_type: "image/png", identify: false, metadata: { identified: true, analyzed: true } }.freeze

    module_function

    # The frame as an unattached PNG blob, read from the cleaned file only, never the upload.
    def frame_blob(video_path, duration)
      Tempfile.create([ "poster", ".png" ]) do |frame|
        frame.close
        seek = duration.to_f >= SEEK ? SEEK : 0
        StoredFile::MediaTools.ffmpeg(video_path, frame.path, [ "-ss", seek.to_s, "-map", "0:v:0", *StoredFile::MediaCleaning::STRIPPING, "-frames:v", "1", "-c:v", "png", "-f", "image2" ])
        File.open(frame.path, "rb") { |io| ActiveStorage::Blob.create_and_upload!(io:, **STORED_AS) }
      end
    end

    # In the transaction that makes the video ready, so a video is never ready without its poster on the way.
    def attach_to(video, blob)
      video.children.create!(kind: "image", slot: "poster", uploader: video.uploader, workspace: video.workspace, state: "processing", upload: blob)
           .tap { |poster| StoredFile::ProcessJob.perform_later(poster, poster.revision) }
    end
  end
end
