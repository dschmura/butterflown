# frozen_string_literal: true

# A rich-text field's direct-upload route: a subclass authorizes in `create` and defines a private `upload_workspace`.
# See /docs/developer/stored-files.
class RichTextUploadsController < DirectUploadsController
  CONTENT_TYPES = StoredFile::UPLOAD_CONTENT_TYPES

  RECORDINGS = %i[audio video].freeze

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
    return render json: { error: t("stored_files.media_unavailable") }, status: :unprocessable_content if recording_without_cleaner?

    # One transaction, so a video refused at its insert takes its blob's row with it.
    ActiveRecord::Base.transaction { super }
  rescue ActiveRecord::RecordInvalid => error
    raise unless error.record.is_a?(StoredFile) && error.record.errors.of_kind?(:base, :videos_waiting)

    render json: { error: t("stored_files.videos_waiting", count: StoredFile::VIDEOS_WAITING_LIMIT) }, status: :unprocessable_content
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
    render json: { error: t("stored_files.file_type_turned_off", file_type: t("stored_files.limits.file_types.#{off}")) }, status: :unprocessable_content
  end

  # The blob is identified and analyzed up front: attaching would otherwise read bytes the browser has not PUT yet.
  def blob_args
    declared = super
    @stored_file_blob_args ||= declared.merge(filename: "upload", content_type: StoredFile.canonical_content_type(declared[:content_type]),
                                              metadata: { identified: true, analyzed: true })
  end

  def direct_upload_json(blob)
    stored_file = StoredFile.create!(state: "waiting", kind: StoredFile.kind_for(blob_args[:content_type]), uploader: Current.user,
                                     workspace: @holding_workspace, upload: blob)
    signed_id = stored_file.signed_id(purpose: :stored_file)
    super.merge("attachable_sgid" => stored_file.attachable_sgid, "signed_id" => signed_id,
                "url" => stored_file_preview_path(signed_id))
  end
end
