class StoredFile < ApplicationRecord
  # A stored file's way from upload to ready. See /docs/developer/stored-files.
  module Processing
    extend ActiveSupport::Concern

    class NotWaiting < StandardError; end

    STUCK_AFTER = 30.minutes
    # The srcset widths, made once by the job: the route serves only these and never transforms on request.
    SIZES = [ 320, 640, 1280, 2048 ].freeze

    included do
      scope :stuck, -> { where(state: "processing", updated_at: ...STUCK_AFTER.ago) }
    end

    # The revision the job is enqueued with: it writes nothing once an edit has moved it on.
    def begin_processing!
      moved = StoredFile.where(id:, state: "waiting").update_all(state: "processing", updated_at: Time.current)
      raise NotWaiting, "stored file #{id} is not waiting" if moved.zero?

      reload.revision
    end

    def bump_revision! = increment!(:revision, touch: true)

    # The lowest of the kind's ceiling in config/stored_files.yml and the holder's own limit.
    def limit_for(key)
      [ StoredFiles.config[kind.to_sym][key], holder&.stored_file_limits&.dig(kind.to_sym, key) ].compact.min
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

    # Takes the row before opening any bytes. Only images until PDFs have their cleaner, so a PDF fails closed.
    def process(revision)
      return unless StoredFile.exists?(id:, state: "processing", revision:)
      return refuse(revision, "no_upload") unless upload.attached?
      return refuse(revision, "not_allowed") unless kind == "image"

      Tempfile.create("stored_file", binmode: true) do |source|
        return refuse(revision, "too_large") unless copied_within(limit_for(:size), source)

        original_content_type = Marcel::MimeType.for(rewound(source))
        cleaned = Cleaning.clean_image(rewound(source), filename: "upload")
        found = Details.extract(rewound(source), filename: details&.dig("filename"))
        made = made_blobs(cleaned, rewound(source).read)
        return purge_made(made) unless committed?(revision, made, state: "ready", details: details.to_h.merge(found), width: cleaned.width, height: cleaned.height,
                                                  original_content_type:, original_key_fingerprint: Original.fingerprint(Original.key))
      end
      upload.purge
    rescue Cleaning::Refused => refusal
      refuse(revision, refusal.reason.to_s)
    end

    private

    # Writes only while the row is still processing at this revision: a later edit always wins.
    def concluded?(revision, **changes)
      StoredFile.where(id:, state: "processing", revision:).update_all(**changes, updated_at: Time.current) == 1
    end

    # Attaches this run's blobs only in the transaction that wins the row, so a losing run never touches the winner's.
    def committed?(revision, made, **changes)
      StoredFile.transaction do
        next false unless concluded?(revision, **changes)

        reload
        file.attach!(made.fetch(:file))
        original.attach!(made.fetch(:original))
        true
      end
    end

    def refuse(revision, reason)
      upload.purge if concluded?(revision, state: "failed", failure: reason)
    end

    def crop_within(width, height)
      crop = edits.to_h["crop"]
      x, y, w, h = crop.values_at("x", "y", "w", "h").map { |value| Integer(value, exception: false) } if crop.is_a?(Hash)
      return [ x, y, w, h ] if [ x, y, w, h ].all?(Integer) && x >= 0 && y >= 0 && w.positive? && h.positive? && x + w <= width && y + h <= height

      side = [ width, height ].min
      [ (width - side) / 2, (height - side) / 2, side, side ]
    end

    # Never attached, so purging them leaves every attachment as it was.
    def purge_made(made)
      made.each_value do |blob|
        blob.variant_records.each { |record| record.image.purge }
        blob.purge
      end
    end

    # Counts the bytes storage holds, not the size the browser declared, and stops at the limit.
    def copied_within(limit, source)
      copied = 0
      upload.download do |chunk|
        copied += chunk.bytesize
        return false if copied > limit

        source.write(chunk)
      end
      true
    end

    def rewound(source)
      source.flush
      source.tap(&:rewind)
    end

    # Under neutral names, and the cleaned copy's size is known, so nothing analyzes it again.
    def made_blobs(cleaned, raw)
      original = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(Original.encrypt(raw, stored_file_id: id)), **Original::STORED_AS)
      file = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(cleaned.bytes), filename: "file.#{cleaned.extension}", content_type: cleaned.content_type,
                                                    identify: false, metadata: { analyzed: true, width: cleaned.width, height: cleaned.height })
      SIZES.each { |width| file.variant(sized_to(width)).processed }
      cropped(file)&.then { |cropping| file.variant(cropping).processed }
      { file:, original: }
    end

    def sized_to(width) = { resize_to_limit: [ width, width ], saver: { strip: true } }

    def cropped(blob)
      width, height = blob.metadata.values_at(:width, :height)
      return unless holder&.stored_file_cropped?(self) && width.is_a?(Integer) && height.is_a?(Integer)

      { crop: crop_within(width, height), saver: { strip: true } }
    end
  end
end
