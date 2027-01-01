class StoredFile < ApplicationRecord
  # A stored file's holder says who owns it and who may see it. See /docs/developer/stored-files.
  SVG_CONTENT_TYPE = "image/svg+xml"
  AUDIO_CONTENT_TYPES = %w[audio/mpeg audio/mp4 audio/aac audio/x-wav audio/x-aiff audio/flac audio/ogg audio/webm audio/opus audio/amr].freeze
  # Marcel names Matroska bytes application/x-matroska, and video/x-matroska only when it is told a .mkv name.
  VIDEO_CONTENT_TYPES = %w[video/mp4 video/quicktime video/x-m4v video/webm video/x-matroska application/x-matroska].freeze
  CAPTION_CONTENT_TYPES = %w[text/vtt application/x-subrip text/plain].freeze
  # Types browsers declare for audio, each answered by the kind's own type.
  AUDIO_TYPE_ALIASES = {
    "audio/mp3" => "audio/mpeg", "audio/mpeg3" => "audio/mpeg", "audio/x-mpeg" => "audio/mpeg",
    "audio/wav" => "audio/x-wav", "audio/wave" => "audio/x-wav", "audio/x-wave" => "audio/x-wav", "audio/vnd.wave" => "audio/x-wav",
    "audio/aiff" => "audio/x-aiff", "audio/x-m4a" => "audio/mp4", "audio/m4a" => "audio/mp4", "audio/3gpp" => "audio/amr"
  }.freeze
  # Captions are left out: they have a route of their own.
  UPLOAD_CONTENT_TYPES = (ApplicationRecord::IMAGE_CONTENT_TYPES + [ "application/pdf", SVG_CONTENT_TYPE ] + AUDIO_CONTENT_TYPES + VIDEO_CONTENT_TYPES).freeze
  CONTENT_TYPES_BY_KIND = {
    "image" => (ApplicationRecord::IMAGE_CONTENT_TYPES + [ SVG_CONTENT_TYPE ]).freeze,
    "pdf" => %w[application/pdf].freeze,
    "audio" => AUDIO_CONTENT_TYPES,
    "video" => VIDEO_CONTENT_TYPES,
    "caption" => CAPTION_CONTENT_TYPES
  }.freeze
  RECORDING_KINDS = %w[audio video].freeze
  FILE_CONTENT_TYPES = %w[image/jpeg image/png application/pdf audio/mp4 video/mp4 text/vtt].freeze
  # The sized copy a document draws, and the editor with it.
  DOCUMENT_SIZE = 1280
  # Lexxy's 32rem cap on a document's image, which document_dimensions fits under.
  DOCUMENT_HEIGHT = 512
  # Room over the largest upload for the nonce and tag the sealer adds.
  SEALING_ROOM = 1.kilobyte
  MAX_COPIES_PER_WRITE = 20
  # One video can hold the one video worker for half an hour, so one writer keeps only so many waiting.
  VIDEOS_WAITING_LIMIT = 10
  AUDIO_WAITING_LIMIT = 10
  WAITING_LIMITS = { "video" => VIDEOS_WAITING_LIMIT, "audio" => AUDIO_WAITING_LIMIT }.freeze
  # A waiting row holds no worker time, and an abandoned upload stays until the sweep, so it counts only this long.
  WAITING_COUNTS_FOR = 1.hour

  include Sealing
  include Processing
  include Reprocessing
  include Animation
  include Poster
  include Captions
  include EmbeddedCaptions
  include Transcript
  include Holding
  include InSet
  include Rehoming
  include ActionText::Attachable

  class NotOwner < StandardError; end

  belongs_to :workspace, optional: true
  belongs_to :holder, polymorphic: true, optional: true
  belongs_to :uploader, class_name: "User", optional: true
  belongs_to :copied_from, class_name: "StoredFile", optional: true
  # The writer whose save made this copy, which the video cap counts against; the uploader stays the source's.
  belongs_to :copied_by, class_name: "User", optional: true

  has_one_attached :upload
  has_one_attached :file
  has_one_attached :original

  serialize :details, coder: JSON
  encrypts :details, :description
  normalizes :description, with: ->(text) { Details.text(text) }

  validates :kind, inclusion: { in: CONTENT_TYPES_BY_KIND.keys }
  # A raw upload stored before uploads were sealed may stay until the job cleans it, so only a changed one is checked.
  validates :upload, content_type: [ Original::STORED_AS[:content_type] ], size: { less_than_or_equal_to: -> { StoredFiles.largest_size + SEALING_ROOM } }, if: -> { attachment_changes.key?("upload") }
  validate :upload_is_sealed, if: -> { attachment_changes.key?("upload") }
  validates :file, content_type: FILE_CONTENT_TYPES, size: { less_than_or_equal_to: -> { StoredFiles.largest_size } }
  validates :original, content_type: %w[application/octet-stream], size: { less_than: -> { StoredFiles.largest_size + SEALING_ROOM } }
  # Counted in the INSERT's own transaction, which SQLite opens IMMEDIATE, so two uploads at once cannot both pass.
  validate :room_for_another_waiting, on: :create, if: -> { kind.in?(WAITING_LIMITS) }

  def self.kind_for(content_type)
    return unless UPLOAD_CONTENT_TYPES.include?(content_type)

    CONTENT_TYPES_BY_KIND.find { |_, types| types.include?(content_type) }.first
  end

  def self.file_type_for(content_type)
    return unless UPLOAD_CONTENT_TYPES.include?(content_type)

    { "application/pdf" => :pdf, SVG_CONTENT_TYPE => :svg }.fetch(content_type) { kind_for(content_type).to_sym }
  end

  def self.canonical_content_type(declared) = AUDIO_TYPE_ALIASES.fetch(declared, declared)

  # In any workspace; nobody is never full, so a re-homed file with no uploader is exempt. See /docs/developer/stored-files.
  # A claim counts only `processing`, so one save's claims count against each other.
  def self.waiting_full?(user, kind, claiming: false)
    return false unless user

    queued = queued_for(user, kind)
    counted = claiming ? queued.where(state: "processing") : queued.where("state = 'processing' OR (state = 'waiting' AND created_at > ?)", WAITING_COUNTS_FOR.ago)
    counted.count >= WAITING_LIMITS.fetch(kind)
  end

  # Called through a holder's association, a bare `where` would count that holder's files alone.
  def self.queued_for(user, kind)
    rows = unscoped.where(kind:)
    rows.where(uploader: user, copied_by: nil).or(rows.where(copied_by: user))
  end

  # How many recordings of the same person's are ahead of it, so that people take turns in its queue. A smaller number goes first.
  def turn
    person = copied_by || uploader
    return 0 unless person && kind.in?(WAITING_LIMITS)

    StoredFile.queued_for(person, kind).where(state: "processing").where.not(id:).count
  end

  def self.waiting_sentence(kind) = I18n.t("stored_files.#{kind}s_waiting", count: WAITING_LIMITS.fetch(kind))

  def waiting_refused? = WAITING_LIMITS.keys.any? { errors.of_kind?(:base, :"#{it}s_waiting") }

  def owner = holder ? holder.stored_file_owner(answered_as) : uploader

  # Someone not signed in is refused first, so no holder or missing uploader can match them nil to nil.
  def visible_to?(user) = !user.nil? && (holder ? holder.stored_file_visible_to?(user, answered_as) : user == uploader)

  # A re-homed file's uploader is the one its holder named, who may never have had the bytes, so the holder must also show it to them.
  def original_for?(user)
    return false if user.nil? || !uploaded? || original_removed?

    (holder ? holder.stored_file_original_for?(user, answered_as) : user == uploader) && (!rehomed? || visible_to?(user))
  end

  def uploaded? = uploader_id.present?

  # The size a document draws the image at, sent ahead of it so its place is held while it loads.
  def document_dimensions
    return unless width && height
    return [ width, height ] if height <= DOCUMENT_HEIGHT

    [ [ (width * DOCUMENT_HEIGHT / height.to_f).round, 1 ].max, DOCUMENT_HEIGHT ]
  end

  # "3:12", or "1:02:05" past an hour; nil until processing has read the length.
  def recording_length
    total = details.to_h["duration"]&.round or return
    hours, rest = total.divmod(3600)
    minutes, seconds = rest.divmod(60)
    hours.positive? ? format("%d:%02d:%02d", hours, minutes, seconds) : format("%d:%02d", minutes, seconds)
  end

  # The uploader check spares every other reader a policy query per file; a holder whose owner is not the uploader must change it.
  def details_link_for?(user)
    return false unless ready_from?(user&.id)

    %i[holder uploader].each { |name| load_with_others(name) { |stored_file| stored_file.ready_from?(user.id) } }
    StoredFilePolicy.new(user, self).update?
  end

  def ready_from?(user_id) = state == "ready" && uploaded? && uploader_id == user_id

  def shown_details_hash = details.to_h.slice(*shown_details)

  def show_detail!(field, by:) = update!(shown_details: (shown_details | [ known_detail!(field, by) ]))

  def hide_detail!(field, by:) = update!(shown_details: shown_details - [ known_detail!(field, by) ])

  # Nil keeps Lexxy's own image node, which holds the alt text and caption; a partial here makes it opaque.
  def to_editor_content_attachment_partial_path = nil

  def attachable_content_type
    load_with_others(:file_attachment, :blob)
    load_with_others(:upload_attachment, :blob) { |stored_file| !stored_file.file.attached? }
    (file.attached? && file.content_type) || (upload.attached? && upload.content_type != Original::STORED_AS[:content_type] && upload.content_type) || { "pdf" => "application/pdf", "audio" => "audio/*", "video" => "video/*" }.fetch(kind, "image/*")
  end

  # The files Action Text found in the same text. What one of them needs to be drawn is loaded for all, in one query.
  attr_writer :found_with

  def recording? = kind.in?(RECORDING_KINDS)

  # [start, label] for each chapter a ready recording's player can seek to; a title joins only once its owner shows the chapters.
  def seekable_chapters
    return [] unless state == "ready" && recording?

    titled = shown_details.include?("chapters")
    Array(details.to_h["chapters"]).filter_map do |chapter|
      label = Details.chapter_label(chapter.is_a?(Hash) && !titled ? chapter.slice("start") : chapter)
      [ chapter["start"], label ] if label
    end
  end

  PlayerChildren = Data.define(:poster, :captions, :cover)

  # A player's poster, caption tracks and cover art, from its ready children in one query; a caption or a cover is drawn once its owner shows it.
  def player_children
    ready = children.where(state: "ready").order(:id).to_a
    shown = ->(child) { child.edits["shown"] == true }
    PlayerChildren.new(poster: ready.find { it.slot == "poster" }, captions: ready.select { it.kind == "caption" && shown.(it) },
                       cover: ready.find { it.slot == "cover" && shown.(it) })
  end

  # Every cover the recording holds, so one still being made takes the choice too.
  def show_cover!(shown, by:)
    raise NotOwner unless owner && by == owner

    covers = children.where(slot: "cover").to_a.presence or raise Processing::NotAPick, "stored file #{id} has no cover"
    transaction { covers.each { |cover| cover.with_lock { cover.update!(edits: cover.edits.merge("shown" => shown == true)) } } }
  end

  # The editor draws from this url; the readers' sanitizer strips it, and no file name or size goes to the editor.
  def to_rich_text_attributes(attributes = {})
    super.merge(url: editor_url).except(:filename, :filesize)
  end

  private

  def load_with_others(name, nested = nil)
    return if new_record? || association(name).loaded?

    records = (@found_with || [ self ]).select { |stored_file| !stored_file.association(name).loaded? && (!block_given? || yield(stored_file)) }
    ActiveRecord::Associations::Preloader.new(records:, associations: { name => nested }).call if records.any?
  end

  # The holder answers for a child as it does for its parent; a file with no parent never loads the association.
  def answered_as = parent_id ? parent : self

  def editor_url
    routes = Rails.application.routes.url_helpers
    id = signed_id(purpose: :stored_file)
    return routes.stored_file_preview_path(id) unless state == "ready"

    kind == "pdf" ? routes.stored_file_path(id) : routes.stored_file_path(id, size: DOCUMENT_SIZE)
  end

  # The sealer alone writes the fingerprint with the upload. One error for one raw upload, so a wrong type or size speaks first.
  def upload_is_sealed
    return if !upload.attached? || errors.include?(:upload)

    errors.add(:upload, :not_sealed) unless original_key_fingerprint_changed? && original_key_fingerprint.present?
  end

  def room_for_another_waiting
    errors.add(:base, :"#{kind}s_waiting", message: StoredFile.waiting_sentence(kind)) if StoredFile.waiting_full?(copied_by || uploader, kind)
  end

  def known_detail!(field, by)
    raise NotOwner unless owner && by == owner
    raise ArgumentError, "unknown detail #{field.inspect}" unless Details::FIELDS.include?(field)

    field
  end
end
