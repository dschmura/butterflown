class StoredFile < ApplicationRecord
  # A video's poster: a frame of its cleaned file, kept as a child image that the image path cleans like any upload.
  # A poster that cannot be made never fails the video. See /docs/developer/stored-files.
  module Poster
    extend ActiveSupport::Concern

    # A second into the picture, past a fade from black; a shorter picture gives its first frame.
    POSTER_SEEK = 1
    POSTER_STORED_AS = { filename: "upload", content_type: "image/png", identify: false, metadata: { identified: true, analyzed: true } }.freeze

    def poster = children.find_by(slot: "poster")

    # In the transaction that makes the video ready; its own savepoint, so a poster that cannot be kept leaves the video ready.
    def attach_poster(blob)
      transaction(requires_new: true) do
        children.create!(kind: "image", slot: "poster", uploader:, workspace:, state: "processing", upload: blob)
                .tap { ProcessJob.perform_later(it, it.revision) }
      end
    rescue StandardError => error
      poster_failed(error, blob)
    end

    private

    # The frame as an unattached PNG blob, from the cleaned file only, never the upload; nil, reported, when it cannot be made.
    def poster_frame_blob(video_path)
      Tempfile.create([ "poster", ".png" ]) do |frame|
        frame.close
        MediaTools.ffmpeg(video_path, frame.path, [ "-ss", poster_seek(video_path).to_s, "-map", "0:v:0", *MediaCleaning::STRIPPING, "-frames:v", "1", "-c:v", "png", "-f", "image2" ])
        raise Cleaning::Refused.new(:not_cleaned) if File.zero?(frame.path)

        File.open(frame.path, "rb") { |io| ActiveStorage::Blob.create_and_upload!(io:, **POSTER_STORED_AS) }
      end
    rescue StandardError => error
      poster_failed(error)
    end

    def poster_seek(video_path)
      picture = MediaCleaning.streams_of(MediaTools.probe(video_path), "video").first.to_h
      Float(picture["duration"], exception: false).to_f >= POSTER_SEEK ? POSTER_SEEK : 0
    end

    def poster_failed(error, blob = nil)
      blob&.purge
      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: id }, source: "stored_file.poster")
      nil
    end
  end
end
