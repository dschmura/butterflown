# The upload route any record's file slot shares: the including controller names the holder through `slot_holder`.
# A refusal comes before anything is stored. See /docs/developer/stored-files.
module UploadsToSlot
  extend ActiveSupport::Concern

  included do
    rate_limit to: StoredFile::NewFileBudget::LIMIT, within: StoredFile::NewFileBudget::WINDOW, scope: StoredFile::NewFileBudget::SCOPE,
      by: -> { Current.user&.id || request.remote_ip }, only: :create,
      with: -> { refuse_slot_upload t("direct_uploads.rate_limited") }
  end

  def create
    holder = slot_holder
    authorize holder, :update?
    slot = params[:slot].to_s
    return head :not_found unless holder.holds_one_file_in?(slot)

    refusal = slot_refusal(holder, slot)
    return refuse_slot_upload(refusal) if refusal

    holder.public_send(:"replace_#{slot}!", upload: params[:file], uploader: Current.user)
    redirect_to_referer
  rescue ActiveRecord::RecordInvalid => error
    raise unless error.record.is_a?(StoredFile) && error.record.errors.of_kind?(:base, :videos_waiting)

    refuse_slot_upload(t("stored_files.videos_waiting", count: StoredFile::VIDEOS_WAITING_LIMIT))
  end

  private

  def slot_holder
    raise NotImplementedError, "#{self.class} must define slot_holder, the record whose slot the upload fills"
  end

  # Judged from the bytes' type and the size alone; nothing is decoded, and the model sniffs again before it stores.
  def slot_refusal(holder, slot)
    file = params[:file]
    return t("direct_uploads.type_not_allowed") unless file.respond_to?(:tempfile)

    type = StoredFile.content_type_of_bytes(file.tempfile)
    kind = StoredFile.kind_of_type(type)
    return t("direct_uploads.type_not_allowed") unless kind&.to_sym.in?(holder.class.public_send(:"#{slot}_kinds"))
    return t("direct_uploads.type_not_allowed") unless kind.in?(StoredFile::Processing::CLEANED_KINDS)
    return t("stored_files.media_unavailable") if kind.in?(StoredFile::Processing::RECORDING_KINDS) && !StoredFile::MediaTools.available?

    size_refusal(holder, kind, type, file.size)
  end

  # A limit of zero is a file type turned off, for the app or the workspace; svg answers to its own limit as well as images'.
  def size_refusal(holder, kind, type, size)
    limits = { kind.to_sym => StoredFile.new(holder:, workspace: holder.try(:workspace), kind:).limit_for(:size) }
    limits[:svg] = svg_limit(holder) if type == StoredFile::SVG_CONTENT_TYPE
    off = limits.find { |file_type, limit| !limit || limit.zero? || StoredFiles.config[file_type][:enabled] == false }
    return t("stored_files.file_type_turned_off", file_type: t("stored_files.limits.file_types.#{off.first}")) if off

    max = limits.values.min
    t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(max)) if size > max
  end

  def svg_limit(holder)
    workspace = holder.try(:workspace)
    workspace && holder.workspace_file_limits_apply? ? workspace.file_limit(:svg, :size) : StoredFiles.config[:svg][:size]
  end

  def redirect_to_referer = redirect_to(url_from(request.referer) || root_path, status: :see_other)

  def refuse_slot_upload(message)
    redirect_to url_from(request.referer) || root_path, status: :see_other, alert: message
  end
end
