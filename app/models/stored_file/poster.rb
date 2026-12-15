class StoredFile < ApplicationRecord
  # A video's poster and a recording's cover art, kept as child images the image path cleans like any upload.
  # A picture that cannot be made never fails its recording. See /docs/developer/stored-files.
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
      with_lock do
        pick = picked_poster!
        children.create!(kind: "image", slot: "poster", uploader:, workspace:, state: "processing", edits: { "poster_pick" => pick }, upload: unanalyzed)
                .tap { ProcessJob.perform_later(it, it.revision) }
      end
    end

    # A second of the recording, clamped to its length; only the poster is remade, so the video's revision stays.
    # A job already waiting reads the new second when it runs, so a burst of picks queues one frame.
    def pick_poster_frame!(seconds, by:)
      raise NotOwner unless owner && by == owner
      raise Processing::NotAPick, "#{seconds.inspect} is not a whole second of a video" unless kind == "video" && seconds.is_a?(Integer)

      with_lock do
        raise Processing::NotAPick, "stored file #{id} is not ready" unless state == "ready"
        refuse_unavailable!

        waiting = frame_waiting?
        picked_poster!({ "poster_at" => seconds.clamp(0, details.to_h["duration"].to_f.floor), "frame_queued_at" => waiting || Time.current.iso8601 }, frame: true)
        PosterJob.perform_later(self) unless waiting
        true
      end
    end

    # For PosterJob: the frame its owner picked last, from the cleaned file; nothing once the video is no longer ready.
    def remake_poster
      with_lock { update!(edits: edits.except("frame_queued_at")) }
      return unless state == "ready" && file.attached?

      file.open { |cleaned| poster_frame_blob(cleaned.path)&.then { attach_poster(it, pick: edits.to_h["frame_pick"]) } }
    end

    # In the transaction that makes the video ready; its own savepoint, so a poster that cannot be kept leaves the video ready.
    # The child carries the pick it was made for, so only the last pick's poster replaces the current one.
    def attach_poster(blob, pick: edits.to_h["poster_pick"]) = attach_picture("poster", blob, edits: { "poster_pick" => pick }.compact)

    # A recording's cover art, hidden until its owner shows it; a cover made again keeps that choice.
    def attach_cover(blob) = attach_picture("cover", blob, edits: { "shown" => children.find_by(slot: "cover")&.edits.to_h["shown"] == true })

    private

    # Under the row's lock: a fresh pick, written beside the row's other edits as they are now.
    def picked_poster!(changes = {}, frame: false)
      SecureRandom.uuid.tap { |pick| update!(edits: edits.merge(changes, "poster_pick" => pick).merge(frame ? { "frame_pick" => pick } : {})) }
    end

    # The time a frame job was queued, while it has not started and is not stuck.
    def frame_waiting?
      queued = edits.to_h["frame_queued_at"]
      queued if queued && Time.zone.parse(queued.to_s)&.after?(Processing::STUCK_AFTER.ago)
    end

    def attach_picture(slot, blob, edits: {})
      transaction(requires_new: true) do
        children.create!(kind: "image", slot:, uploader:, workspace:, state: "processing", edits:, upload: blob).tap { ProcessJob.perform_later(it, it.revision) }
      end
    rescue StandardError => error
      poster_failed(error, blob)
    end

    # The frame from the cleaned file only, never the upload.
    def poster_frame_blob(video_path) = picture_blob(video_path, seek: -> { poster_seek(video_path) }) { [ "-map", "0:v:0" ] }

    # The attached picture of the bytes being cleaned, since the cleaned file keeps none; nil when there is none.
    def cover_blob(source_path)
      picture_blob(source_path) do
        cover = MediaCleaning.streams_of(MediaTools.probe(source_path), "video").find { it["disposition"].is_a?(Hash) && it["disposition"]["attached_pic"] == 1 }
        [ "-map", "0:#{Integer(cover["index"])}" ] if cover
      end
    end

    # One picture as an unattached PNG blob, from the stream the block picks; nil, reported, when it cannot be made.
    def picture_blob(path, seek: nil)
      picking = yield or return
      second = seek&.call
      Tempfile.create([ "picture", ".png" ]) do |frame|
        frame.close
        MediaTools.ffmpeg(path, frame.path, [ *picking, *MediaCleaning::STRIPPING, "-frames:v", "1", "-c:v", "png", "-f", "image2" ], seek: second)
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
