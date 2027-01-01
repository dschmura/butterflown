# frozen_string_literal: true

# A rich-text field's direct-upload route: a subclass authorizes in `create` and defines a private `upload_workspace`.
# See /docs/developer/stored-files.
class RichTextUploadsController < DirectUploadsController
  CONTENT_TYPES = StoredFile::UPLOAD_CONTENT_TYPES

  RECORDINGS = StoredFile::RECORDING_KINDS.map(&:to_sym).freeze

  def self.limits_for(workspace)
    return StoredFiles.config.slice(:image, :pdf, :svg, *RECORDINGS).transform_values { it[:enabled] != false && it[:size] } unless workspace

    image = workspace.file_limit(:image, :size)
    { image:, pdf: workspace.file_limit(:pdf, :size), svg: image && workspace.file_limit(:svg, :size),
      **RECORDINGS.index_with { workspace.file_limit(it, :size) } }
  end

  def self.editor_limits(workspace = nil)
    limits = limits_for(workspace)
    RECORDINGS.each { limits[it] = false } unless StoredFile::MediaTools.available?
    types = (CONTENT_TYPES + StoredFile::AUDIO_TYPE_ALIASES.keys).select do |type|
      limits[StoredFile.file_type_for(StoredFile.canonical_content_type(type))]
    end
    { types:, **limits.transform_values { it || 0 } }
  end

  def create
    verify_authorized
    @holding_workspace = upload_workspace or raise "#{self.class}#upload_workspace answered no workspace"
    return refuse_file_type_turned_off if CONTENT_TYPES.include?(blob_args[:content_type]) && !file_type_size
    return render json: { error: StoredFiles.media_unavailable_sentence(StoredFile.file_type_for(blob_args[:content_type])) }, status: :unprocessable_content if recording_without_cleaner?

    super
  rescue Workspace::Storage::Full
    render json: { error: t("stored_files.storage_full") }, status: :insufficient_storage
  rescue ActiveRecord::RecordInvalid => error
    raise unless error.record.is_a?(StoredFile) && error.record.waiting_refused?

    # A status of its own: Active Storage hands the editor nothing else.
    render json: { error: StoredFile.waiting_sentence(error.record.kind) }, status: :conflict
  end

  private

  def upload_workspace
    raise NotImplementedError, "#{self.class} must define upload_workspace, the workspace its uploads belong to"
  end

  def allowed_content_types = CONTENT_TYPES

  def max_byte_size = file_type_size

  def file_type_size = self.class.limits_for(@holding_workspace)[StoredFile.file_type_for(blob_args[:content_type])]

  def recording_without_cleaner? = StoredFile.file_type_for(blob_args[:content_type]).in?(RECORDINGS) && !StoredFile::MediaTools.available?

  def refuse_file_type_turned_off
    file_type = StoredFile.file_type_for(blob_args[:content_type])
    off = file_type == :svg && !self.class.limits_for(@holding_workspace)[:image] ? :image : file_type
    render json: { error: StoredFiles.turned_off_sentence(off) }, status: :unprocessable_content
  end

  def blob_args
    declared = super
    @stored_file_blob_args ||= declared.merge(filename: "upload", content_type: StoredFile.canonical_content_type(declared[:content_type]))
  end

  def create_stored_file(kind) = StoredFile.create!(state: "waiting", kind:, uploader: Current.user, workspace: @holding_workspace)

  # A row and no blob: the bytes are sent to the app, which seals them before any is stored.
  def accepted_upload_json
    content_type = blob_args[:content_type]
    byte_size = blob_args[:byte_size].to_i
    @holding_workspace.check_storage_room!(byte_size)
    stored_file = create_stored_file(StoredFile.kind_for(content_type))
    declared = StoredFile::DeclaredUpload.new(stored_file_id: stored_file.id, byte_size:, checksum: blob_args[:checksum])
    signed_id = stored_file.signed_id(purpose: :stored_file)

    # Only what the editor reads; its own image preview never depends on `previewable`, and no other kind has one.
    { attachable_sgid: stored_file.attachable_sgid, signed_id:, url: stored_file_preview_path(signed_id), previewable: false,
      filename: blob_args[:filename], content_type:, byte_size:,
      direct_upload: { url: stored_file_upload_path(token: declared.token), headers: { "Content-Type" => content_type } } }
  end
end
