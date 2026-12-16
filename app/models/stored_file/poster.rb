class StoredFile < ApplicationRecord
  # A video's poster and a recording's cover art, kept as child images the image path cleans like any upload.
  # A picture that cannot be made never fails its recording. See /docs/developer/stored-files.
  module Poster
    extend ActiveSupport::Concern

    # A second into the picture, past a fade from black; a shorter picture gives its first frame.
    POSTER_SEEK = 1

    def poster = children.find_by(slot: "poster")

    # An image uploaded as the poster, its kind by its bytes as a slot's is; the caller decides who may, as for any holding verb.
    def replace_poster!(upload:, uploader:)
      uploaded_kind = StoredFile.kind_of_type(StoredFile.content_type_of_bytes(upload))
      raise HoldsFiles::WrongKind, "a poster is an image, not #{uploaded_kind || "these bytes"}" unless kind == "video" && uploaded_kind == "image"

      child = nil
      with_lock { child = seal_picture!("poster", upload, uploader:, edits: { "poster_pick" => picked_poster! }) }
    rescue StandardError
      child&.release_unstored
      raise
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

      frame = file.open { |cleaned| poster_frame(cleaned.path) }
      attach_poster(frame, pick: edits.to_h["frame_pick"]) if frame
    ensure
      frame&.close!
    end

    # The child carries the pick it was made for, so only the last pick's poster replaces the current one.
    def attach_poster(picture, pick: edits.to_h["poster_pick"]) = attach_picture("poster", picture) { { "poster_pick" => pick }.compact }

    # A recording's cover art, hidden until its owner shows it; a cover made again keeps that choice.
    def attach_cover(picture) = attach_picture("cover", picture) { { "shown" => children.find_by(slot: "cover")&.edits.to_h["shown"] == true } }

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

    # Its own transaction, after the recording's: the bytes are stored at the commit, and storage refusing them must not reach it.
    # A picture of a recording whose original was removed keeps none either, though removed since this instance was read.
    def attach_picture(slot, picture)
      child = nil
      transaction(requires_new: true) do
        original_removed_at = StoredFile.where(id:).pick(:original_removed_at)
        child = seal_picture!(slot, picture, uploader:, edits: yield, original_removed_at:)
      end
    rescue StandardError => error
      poster_failed(error)
      child&.release_unstored
    end

    def seal_picture!(slot, picture, **attributes)
      StoredFile.create_sealed!(picture, parent: self, kind: "image", slot:, workspace:, state: "processing", **attributes)
                .tap { ProcessJob.perform_later(it, it.revision) }
    end

    # The caller closes it; nil when the recording has no picture or it cannot be made.
    def recording_picture(cleaned_path, source_path)
      case kind
      when "video" then poster_frame(cleaned_path)
      when "audio" then cover_picture(source_path)
      end
    end

    def attach_recording_picture(picture) = kind == "video" ? attach_poster(picture) : attach_cover(picture)

    # The frame from the cleaned file only, never the upload.
    def poster_frame(video_path) = picture_file(video_path, seek: -> { poster_seek(video_path) }) { [ "-map", "0:v:0" ] }

    # The attached picture of the bytes being cleaned, since the cleaned file keeps none; nil when there is none.
    def cover_picture(source_path)
      picture_file(source_path) do
        cover = MediaCleaning.streams_of(MediaTools.probe(source_path), "video").find { it["disposition"].is_a?(Hash) && it["disposition"]["attached_pic"] == 1 }
        [ "-map", "0:#{Integer(cover["index"])}" ] if cover
      end
    end

    # One picture as an open temporary PNG, from the stream the block picks; nil, reported, when it cannot be made.
    def picture_file(path, seek: nil)
      picking = yield or return
      second = seek&.call
      picture = Tempfile.new([ "picture", ".png" ], binmode: true)
      MediaTools.ffmpeg(path, picture.path, [ *picking, *MediaCleaning::STRIPPING, "-frames:v", "1", "-c:v", "png", "-f", "image2" ], seek: second)
      raise Cleaning::Refused.new(:not_cleaned) if File.zero?(picture.path)

      picture
    rescue StandardError => error
      picture&.close!
      poster_failed(error)
    end

    # The owner's pick, else a second in; past the picture's end, its last whole second.
    def poster_seek(video_path)
      picture = MediaCleaning.streams_of(MediaTools.probe(video_path), "video").first.to_h
      length = Float(picture["duration"], exception: false).to_f
      seek = edits.to_h["poster_at"] || POSTER_SEEK
      seek < length ? seek : [ length.ceil - 1, 0 ].max
    end

    def poster_failed(error)
      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: id }, source: "stored_file.poster")
      nil
    end
  end
end
