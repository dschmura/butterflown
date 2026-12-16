# The upload route any record's file slot shares: the including controller names the holder through `slot_holder`.
# A refusal comes before anything is stored. See /docs/developer/stored-files.
module UploadsToSlot
  extend ActiveSupport::Concern
  include ChecksUploads

  def create
    holder = slot_holder
    authorize holder, :update?
    slot = params[:slot].to_s
    return head :not_found unless holder.holds_one_file_in?(slot)

    refusal = slot_refusal(holder, slot)
    return refuse_upload(refusal) if refusal

    holder.public_send(:"replace_#{slot}!", upload: params[:file], uploader: Current.user)
    redirect_to_referer
  rescue ActiveRecord::RecordInvalid => error
    raise unless error.record.is_a?(StoredFile) && error.record.waiting_refused?

    refuse_upload(StoredFile.waiting_sentence(error.record.kind))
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
    return StoredFiles.media_unavailable_sentence(kind) if kind.in?(StoredFile::RECORDING_KINDS) && !StoredFile::MediaTools.available?

    size_refusal(holder, kind, type, file.size)
  end

  def redirect_to_referer = redirect_to(url_from(request.referer) || root_path, status: :see_other)
end
