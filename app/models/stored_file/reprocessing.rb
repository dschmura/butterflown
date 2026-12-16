class StoredFile < ApplicationRecord
  # See /docs/developer/files-processing.
  module Reprocessing
    TRACK_EDITS = { "audio" => "audio_track", "video" => "video_track" }.freeze

    # Locked, so another pick written since this file was read is kept.
    def reprocess!(by:, edits: {})
      raise NotOwner unless owner && by == owner

      read_at = revision
      with_lock do
        raise Processing::NotReprocessable, "stored file #{id} had its original removed" if original_removed?
        next false if unchanged_by?(edits)
        raise Processing::NotReprocessable, "stored file #{id} has no original or sealed upload" unless original.attached? || upload_sealed?
        refuse_unavailable!
        refuse_another_waiting! if kind.in?(WAITING_LIMITS)

        moved = StoredFile.where(id:, state: Processing::REPROCESSABLE_STATES, revision: read_at)
                          .update_all(state: "processing", failure: nil, revision: read_at + 1, edits: edited_with(edits), processing_started_at: nil, updated_at: Time.current)
        raise Processing::NotReprocessable, "stored file #{id} is not ready or failed at revision #{read_at}" if moved.zero?

        ProcessJob.perform_later(self, reload.revision)
        true
      end
    end

    def tracks(stream_kind) = Array(details.to_h["streams"]).select { it.is_a?(Hash) && it["kind"] == stream_kind }

    def pick_track!(stream_kind, track, by:)
      raise Processing::NotAPick, "no #{stream_kind} track #{track.inspect}" unless track.nil? || (track.is_a?(Integer) && tracks(stream_kind).any? { it["track"] == track })

      reprocess!(by:, edits: { TRACK_EDITS.fetch(stream_kind) => track })
    end

    private

    def edited_with(changes) = edits.to_h.merge(changes).reject { |key, value| value.nil? && changes.key?(key) }

    def unchanged_by?(changes) = state == "ready" && changes.any? && edited_with(changes) == edits.to_h

    def refuse_unavailable!
      limit = workspace_limit(kind_file_type, :size)
      raise Processing::Unavailable.new(:file_type_turned_off) if !limit || limit.zero?
      raise Processing::Unavailable.new(:media_unavailable) if recording? && !MediaTools.available?
    end

    def refuse_another_waiting!
      room_for_another_waiting
      raise ActiveRecord::RecordInvalid, self if waiting_refused?
    end
  end
end
