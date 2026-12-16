class StoredFile < ApplicationRecord
  # A stored file's way from upload to ready. See /docs/developer/stored-files.
  module Processing
    extend ActiveSupport::Concern

    class NotWaiting < StandardError; end
    class NotReprocessable < StandardError; end
    class NotAPick < ArgumentError; end
    class SlowDrawing < StandardError; end

    # A pick that would take a playing file offline: the media tools are off, or its file type is turned off.
    class Unavailable < StandardError
      attr_reader :reason

      def initialize(reason)
        @reason = reason
        super("cannot clean again: #{reason}")
      end
    end

    STUCK_AFTER = 30.minutes
    # Kinds with a cleaner; any other is refused before its bytes are read.
    CLEANED_KINDS = %w[image pdf audio video].freeze
    # Their tags are read from the upload before cleaning drops them all.
    RECORDING_KINDS = %w[audio video].freeze
    # The srcset widths, made once by the job: the route serves only these and never transforms on request.
    SIZES = [ 320, 640, 1280, 2048 ].freeze
    REPROCESSABLE_STATES = %w[ready failed].freeze
    # The edit a track pick writes, which the cleaners read as audio_track: and video_track:.
    TRACK_EDITS = { "audio" => "audio_track", "video" => "video_track" }.freeze
    # A parent's children of which it holds one: a newer one, once ready, releases the earlier.
    ONE_CHILD_SLOTS = %w[poster cover].freeze

    included do
      scope :stuck, -> {
        processing = where(state: "processing")
        processing.where(processing_started_at: ...STUCK_AFTER.ago)
                  .or(processing.where(processing_started_at: nil, updated_at: ...StoredFiles.config.sweep_after.ago))
      }
      # An upload kept because its key is missing has its fingerprint, so it is never one of these.
      scope :refused_upload_left, -> { where(state: "failed", original_key_fingerprint: nil, updated_at: ...STUCK_AFTER.ago) }
    end

    class_methods do
      # What the bytes are, whatever a browser declared.
      def content_type_of_bytes(io) = Marcel::MimeType.for(io)

      def kind_of_type(type) = CONTENT_TYPES_BY_KIND.find { |_kind, types| types.include?(type) }&.first
    end

    # The revision the job is enqueued with: it writes nothing once an edit has moved it on.
    def begin_processing!
      moved = StoredFile.where(id:, state: "waiting").update_all(state: "processing", updated_at: Time.current)
      raise NotWaiting, "stored file #{id} is not waiting" if moved.zero?

      reload.revision
    end

    def bump_revision! = increment!(:revision, touch: true)

    # Cleans the file again from its own sealed bytes under a new revision, so a job at the old one writes nothing.
    # Under the row's lock, so another pick's edit written since this file was read is kept; the revision read first still guards.
    def reprocess!(by:, edits: {})
      raise NotOwner unless owner && by == owner

      read_at = revision
      with_lock do
        raise NotReprocessable, "stored file #{id} had its original removed" if original_removed?
        next false if unchanged_by?(edits)
        raise NotReprocessable, "stored file #{id} has no original or sealed upload" unless original.attached? || upload_sealed?
        refuse_unavailable!
        refuse_another_waiting! if kind.in?(WAITING_LIMITS)

        moved = StoredFile.where(id:, state: REPROCESSABLE_STATES, revision: read_at)
                          .update_all(state: "processing", failure: nil, revision: read_at + 1, edits: edited_with(edits), processing_started_at: nil, updated_at: Time.current)
        raise NotReprocessable, "stored file #{id} is not ready or failed at revision #{read_at}" if moved.zero?

        ProcessJob.perform_later(self, reload.revision)
        true
      end
    end

    # The streams of a kind processing stored for this file, for the owner to pick among.
    def tracks(stream_kind) = Array(details.to_h["streams"]).select { it.is_a?(Hash) && it["kind"] == stream_kind }

    # A track from the stored list, or nil for the track as uploaded; false when a ready file already plays it.
    def pick_track!(stream_kind, track, by:)
      raise NotAPick, "no #{stream_kind} track #{track.inspect}" unless track.nil? || (track.is_a?(Integer) && tracks(stream_kind).any? { it["track"] == track })

      reprocess!(by:, edits: { TRACK_EDITS.fetch(stream_kind) => track })
    end

    def opened_original = unsealed(original)

    # The upload's plain bytes and the type its bytes are, for an image still waiting or processing; else nil.
    def preview_upload
      return unless kind == "image" && upload.attached? && upload.content_type != "application/pdf" && state.in?(%w[waiting processing])

      bytes = upload_sealed? ? opened_upload.then { |opened| opened.read.tap { opened.close! } } : upload.download
      type = Marcel::MimeType.for(StringIO.new(bytes))
      [ bytes, type ] if ApplicationRecord::IMAGE_CONTENT_TYPES.include?(type)
    rescue ActiveStorage::FileNotFoundError, Original::Unreadable
      nil
    end

    def limit_for(key)
      [ workspace_limit(kind_file_type, key) || 0, holder&.stored_file_limits&.dig(kind.to_sym, key) ].compact.min
    end

    def sized(width)
      raise ArgumentError, "#{width} is not one of #{SIZES}" unless SIZES.include?(width)

      file.variant(sized_to(width))
    end

    # The cleaned file cut to `edits["crop"]`, in the file's own pixels, or to a centred square when that crop does not fit.
    def public_variant
      cropping = cropped(file.blob) if file.attached?
      file.variant(cropping) if cropping
    end

    # A file whose job never started is queued once more before it is failed.
    def sweep_stuck
      never_started = processing_started_at.nil? && details.to_h["requeued_revision"] != revision
      never_started ? requeue : fail_stuck!(revision)
    end

    # The same guarded refusal, so a job that finishes first wins.
    def fail_stuck!(revision) = refuse(revision, "stuck")

    # For the sweep: asked again under the lock, so an upload sealed since the sweep found the row is kept.
    def sweep_refused_upload
      left = with_lock { upload.blob.tap { upload.detach } if StoredFile.refused_upload_left.exists?(id) && upload.attached? }
      left&.purge
    end

    # For the job, once its retries of a transient cell failure run out.
    def fail_unavailable!(revision) = refuse(revision, "cleaner_unavailable")

    def fail_too_large!(revision) = refuse(revision, "too_large")

    def process(revision)
      return unless start_attempt(revision)
      return refuse(revision, "not_allowed") unless kind.in?(CLEANED_KINDS)
      return refuse(revision, "original_removed") if copying_removed_original?
      return refuse(revision, "no_upload") unless upload.attached? || sealed_source&.original&.attached?
      return refuse(revision, "file_type_turned_off") unless workspace_limit(kind_file_type, :size)

      Tempfile.create("stored_file", binmode: true) do |source|
        return refuse(revision, "too_large") unless copied_within(limit_for(:size), source)

        process_copy(source, revision)
      end
    rescue Cleaning::Refused => refusal
      return refuse(revision, refusal.reason.to_s) unless refusal.deadline?

      end_attempt(revision)
      raise SlowDrawing, "drawing stopped at its deadline"
    rescue HotCell::TransientFailure
      end_attempt(revision)
      raise
    rescue Original::Unreadable, ActiveStorage::FileNotFoundError => error
      return refuse(revision, "original_removed") if copying_removed_original?
      raise if error.is_a?(ActiveStorage::FileNotFoundError)

      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: id }, source: "stored_file.process")
      refuse(revision, "source_unreadable")
    end

    private

    # Marked only once queued, so a job the queue refused is tried again at the next sweep. A second job for a file already cleaned writes nothing.
    def requeue
      queued_at = revision
      return unless ProcessJob.perform_later(self, queued_at)

      with_lock do
        next unless state == "processing"

        # A lowered size limit would make an earlier file invalid, and leave it to be queued at every sweep.
        self.details = details.to_h.merge("requeued_revision" => queued_at)
        save!(validate: false)
      end
    end

    # A nil edit removes its key, so the cleaner falls back to what the upload plays.
    def edited_with(changes) = edits.to_h.merge(changes).reject { |key, value| value.nil? && changes.key?(key) }

    # A failed file is cleaned again even with nothing changed, so its owner can retry it.
    def unchanged_by?(changes) = state == "ready" && changes.any? && edited_with(changes) == edits.to_h

    # Checked before a pick starts work, as the slot route checks an upload, so the file stays ready.
    def refuse_unavailable!
      limit = workspace_limit(kind_file_type, :size)
      raise Unavailable.new(:file_type_turned_off) if !limit || limit.zero?
      raise Unavailable.new(:media_unavailable) if kind.in?(RECORDING_KINDS) && !MediaTools.available?
    end

    def process_copy(source, revision)
      file_type = processed_file_type(source)
      reason = file_type_refusal(file_type, source)
      return refuse(revision, reason) if reason

      # A recording's tags are read before cleaning, which drops them; every other kind's after, so a refused file is never read.
      recorded = details_from(rewound(source), file_type) if kind.in?(RECORDING_KINDS)
      cleaned = Timing.publish("clean", self, bytes: source.size) { cleaned_from(rewound(source), file_type) }
      # A rewrite can grow a file, so the cleaned copy is held to the same limit before anything is stored.
      return refuse(revision, "too_large") if cleaned.size > limit_for(:size)

      found = recorded || details_from(rewound(source), file_type)
      found = found.merge("duration" => duration_of(cleaned)) if kind.in?(RECORDING_KINDS)
      made = made_blobs(cleaned, rewound(source))
      picture = recording_picture(cleaned.path, rewound(source).path)
      return drop_losing_run(revision, made) unless conclude_with(revision, made, **ready_changes(cleaned, found, source))

      attach_recording_picture(picture) if picture
      upload.purge
      refresh_holder
    ensure
      picture&.close!
      cleaned&.discard
    end

    # Kind first: a PDF whose bytes sniff as an image still goes to the PDF cleaner, which refuses it.
    def processed_file_type(source)
      return kind.to_sym if kind.in?(%w[pdf audio video])

      content_type_of(source) == SVG_CONTENT_TYPE ? :svg : :image
    end

    def file_type_refusal(file_type, source)
      return unless file_type == :svg
      return "file_type_turned_off" unless workspace_limit(:svg, :size)

      "too_large" if source.size > workspace_limit(:svg, :size)
    end

    def cleaned_from(source, file_type)
      case file_type
      when :pdf then PdfCleaning.clean(source)
      when :audio then AudioCleaning.clean(source, seconds: workspace_limit(:audio, :seconds), track: edits.to_h["audio_track"])
      when :video then VideoCleaning.clean(source, **video_limits, audio_track: edits.to_h["audio_track"], video_track: edits.to_h["video_track"])
      when :svg then SvgDrawing.draw(source)
      when :image then Cleaning.clean_image(source, pixels: workspace_limit(:image, :pixels), longest_side: workspace_limit(:image, :longest_side))
      end
    end

    # A PDF's image tags mean something else (its Creator wrote it); an SVG's XML is never handed to exiftool.
    def details_from(source, file_type)
      case file_type
      when :pdf then {}
      when :audio, :video then recording_details(source)
      when :svg then { "alt" => Details.text(SvgDrawing.suggested_alt(source)) }.compact
      when :image then Details.extract(source, filename: details&.dig("filename"))
      end
    end

    # ffprobe never sees bytes that are not a recording of the kind: the cleaner refuses those before any tool reads them.
    def recording_details(source)
      return {} unless CONTENT_TYPES_BY_KIND.fetch(kind).include?(content_type_of(source))

      report = MediaTools.probe(source.path)
      Details.from_probe(report).merge("streams" => Details.streams(report))
    end

    def ready_changes(cleaned, found, source)
      { state: "ready", details: details.to_h.merge(found), width: cleaned.width, height: cleaned.height,
        original_content_type: content_type_of(source) }
    end

    # A recording's length, read from the cleaned file: never a detail its owner hides, and never the upload's own claim.
    def duration_of(cleaned) = MediaCleaning.duration(cleaned.path)

    def video_limits
      { seconds: workspace_limit(:video, :seconds), short_side: workspace_limit(:video, :short_side), fps: workspace_limit(:video, :frames_per_second) }
    end

    # An SVG is drawn as an image, so it takes the image file type too.
    def kind_file_type = kind.to_sym

    def workspace_limit(file_type, key)
      return workspace.file_limit(file_type, key) if workspace && (holder.nil? || holder.workspace_file_limits_apply?)

      limits = StoredFiles.config[file_type.to_sym]
      limits[:enabled] != false && limits[key]
    end

    # Stamps when this attempt started and sets nothing else, so updated_at keeps the claim's time.
    def start_attempt(revision) = StoredFile.where(id:, state: "processing", revision:).update_all(processing_started_at: Time.current) == 1

    def end_attempt(revision) = StoredFile.where(id:, state: "processing", revision:).update_all(processing_started_at: nil)

    # Writes only while the row is still processing at this revision: a later edit always wins.
    def conclude(revision, **changes)
      StoredFile.where(id:, state: "processing", revision:).update_all(**changes, updated_at: Time.current) == 1
    end

    # Attaches this run's blobs only in the transaction that wins the row, so a losing run never touches the winner's.
    def conclude_with(revision, made, **changes)
      changes[:original_key_fingerprint] = newest_key_fingerprint if made[:original]
      StoredFile.transaction do
        next false if copying_removed_original?
        next false unless conclude(revision, **changes)

        reload
        file.attach!(made.fetch(:file))
        original_removed? ? drop_sealed_bytes!(made[:original]) : keep_original(made[:original])
        release_replaced
        true
      end
    end

    # Only earlier files go, so of two replacements the later one wins whichever is ready first.
    # A poster made for a pick the video no longer holds goes itself, so the last pick wins whichever is made first.
    def release_replaced
      return release! if superseded_poster?

      replaced_files&.where(id: ...id)&.find_each(&:release!)
    end

    def superseded_poster? = slot == "poster" && parent_id && StoredFile.find(parent_id).edits.to_h["poster_pick"] != edits.to_h["poster_pick"]

    # A slot's files, or a parent's children in a slot it holds one of; nil for any other file.
    def replaced_files
      return StoredFile.where(parent_id:, slot:) if parent_id && slot.in?(ONE_CHILD_SLOTS)

      StoredFile.where(holder_type:, holder_id:, slot:, parent_id: nil) if parent_id.nil? && holder&.holds_one_file_in?(slot)
    end

    # The same count as an upload's, against whoever this file counts against once it is processing again.
    def refuse_another_waiting!
      room_for_another_waiting
      raise ActiveRecord::RecordInvalid, self if waiting_refused?
    end

    # Read afresh once the row is won, since its upload may have been sealed, or its original removed, after this instance was read.
    def refuse(revision, reason)
      refused_upload = nil
      won = StoredFile.transaction do
        next false unless conclude(revision, state: "failed", failure: reason)

        current = StoredFile.find(id)
        if current.original_removed? then current.drop_sealed_bytes!
        elsif !current.upload_key_missing?
          current.update_columns(original_key_fingerprint: nil) unless original_stored?
          refused_upload = current.upload_attachment
        end
        true
      end
      return false unless won

      refused_upload&.purge
      refresh_holder
      true
    end

    # The holder's readers redraw the figure; a refresh carries no content, and its failure never undoes the conclusion.
    def refresh_holder
      broadcast_refresh_to(holder) if holder
    rescue StandardError => error
      Rails.logger.error("Broadcast failed for StoredFile##{id}: #{error.class}: #{error.message}")
    end

    def crop_within(width, height)
      crop = edits.to_h["crop"]
      x, y, w, h = crop.values_at("x", "y", "w", "h").map { |value| Integer(value, exception: false) } if crop.is_a?(Hash)
      return [ x, y, w, h ] if [ x, y, w, h ].all?(Integer) && x >= 0 && y >= 0 && w.positive? && h.positive? && x + w <= width && y + h <= height

      side = [ width, height ].min
      [ (width - side) / 2, (height - side) / 2, side, side ]
    end

    # The refusal is guarded as every write is, so a run an edit overtook writes nothing.
    def drop_losing_run(revision, made)
      purge_made(made)
      refuse(revision, "original_removed") if copying_removed_original?
    end

    # Never attached, so purging them leaves every attachment as it was.
    def purge_made(made)
      made.compact.each_value do |blob|
        blob.variant_records.each { |record| record.image.purge }
        blob.purge
      end
    end

    # Counts the bytes storage holds, not the size the browser declared, and stops at the limit.
    def copied_within(limit, source)
      copied = 0
      each_chunk_to_process do |chunk|
        copied += chunk.bytesize
        return false if copied > limit

        source.write(chunk)
      end
      true
    end

    # An upload from the version before sealing is read raw. A copy has none: its bytes are its source's original,
    # opened here rather than in the save that made it.
    def each_chunk_to_process(&)
      return upload.download(&) if upload.attached? && !upload_sealed?

      opened = upload_sealed? ? opened_upload : sealed_source.opened_original
      opened.each(nil, Original::CHUNK_BYTES, &)
    ensure
      opened&.close!
    end

    # A file cleaned before has its own original, which a reprocess reads; a first copy has only its source's.
    def sealed_source = original.attached? ? self : copied_from

    # Asked of the database each time, since the source's original can be removed while this copy is being made.
    def copying_removed_original?
      !upload.attached? && !original.attached? && StoredFile.where(id: copied_from_id).where.not(original_removed_at: nil).exists?
    end

    def rewound(source)
      source.flush
      source.tap(&:rewind)
    end

    def content_type_of(source) = Marcel::MimeType.for(rewound(source))

    # Under neutral names, and the cleaned copy's size is known, so nothing analyzes it again.
    def made_blobs(cleaned, source)
      original = sealed_from(source) unless keeps_sealed_bytes?
      file = cleaned.reading do |io|
        ActiveStorage::Blob.create_and_upload!(io:, filename: "file.#{cleaned.extension}", content_type: cleaned.content_type,
                                               identify: false, metadata: { analyzed: true, width: cleaned.width, height: cleaned.height }.compact)
      end
      if kind == "image"
        SIZES.each { |width| file.variant(sized_to(width)).processed }
        cropped(file)&.then { |cropping| file.variant(cropping).processed }
      end
      { file:, original: }
    end

    def sealed_from(source)
      sealed = sealed_file(source.path)
      ActiveStorage::Blob.create_and_upload!(io: sealed, **Original::STORED_AS)
    ensure
      sealed&.close!
    end

    def sized_to(width) = { resize_to_limit: [ width, width ], saver: { strip: true } }

    def cropped(blob)
      width, height = blob.metadata.values_at(:width, :height)
      return unless holder&.stored_file_cropped?(self) && width.is_a?(Integer) && height.is_a?(Integer)

      { crop: crop_within(width, height), saver: { strip: true } }
    end
  end
end
