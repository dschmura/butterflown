class StoredFile < ApplicationRecord
  # A video's poster: a frame of its cleaned file, kept as a child image that the image path cleans like any upload.
  # A poster that cannot be made never fails the video. See /docs/developer/stored-files.
  module Poster
    extend ActiveSupport::Concern

    # A second into the picture, past a fade from black; a shorter picture gives its first frame.
    POSTER_SEEK = 1
    POSTER_STORED_AS = { filename: "upload", content_type: "image/png", identify: false, metadata: { identified: true, analyzed: true } }.freeze

    def poster = children.find_by(slot: "poster")

    # An image uploaded as the poster, its kind by its bytes as a slot's is; the caller decides who may, as for any holding verb.
    def replace_poster!(upload:, uploader:)
      type = StoredFile.content_type_of_bytes(upload)
      raise HoldsFiles::WrongKind, "a poster is an image, not #{StoredFile.kind_of_type(type) || "these bytes"}" unless kind == "video" && StoredFile.kind_of_type(type) == "image"

      unanalyzed = { io: upload, filename: "upload", content_type: type, identify: false, metadata: { identified: true, analyzed: true } }
      children.create!(kind: "image", slot: "poster", uploader:, workspace:, state: "processing", upload: unanalyzed).tap { ProcessJob.perform_later(it, it.revision) }
    end

    # A second of the recording, clamped to its length; only the poster is remade, so the video's revision stays.
    def pick_poster_frame!(seconds, by:)
      raise NotOwner unless owner && by == owner
      raise Processing::NotAPick, "#{seconds.inspect} is not a whole second of a ready video" unless kind == "video" && state == "ready" && seconds.is_a?(Integer)

      update!(edits: edits.merge("poster_at" => seconds.clamp(0, details.to_h["duration"].to_f.floor)))
      PosterJob.perform_later(self)
    end

    # For PosterJob: the frame its owner picked, from the cleaned file; nothing once the video is no longer ready.
    def remake_poster
      return unless state == "ready" && file.attached?

      file.open { |cleaned| poster_frame_blob(cleaned.path)&.then { attach_poster(it) } }
    end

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

    # The owner's pick, else a second in; past the picture's end, its last whole second.
    def poster_seek(video_path)
      picture = MediaCleaning.streams_of(MediaTools.probe(video_path), "video").first.to_h
      length = Float(picture["duration"], exception: false).to_f
      seek = edits.to_h["poster_at"] || POSTER_SEEK
      seek < length ? seek : [ length.ceil - 1, 0 ].max
    end

    def poster_failed(error, blob = nil)
      blob&.purge
      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: id }, source: "stored_file.poster")
      nil
    end
  end
end
