# The upload route any record's file slot shares: the including controller names the holder through `slot_holder`.
# A refusal comes before anything is stored. See /docs/developer/stored-files.
module UploadsToSlot
  extend ActiveSupport::Concern
  include ChecksUploads

  def create
    holder = slot_holder
    authorize holder, :update?
    slot = params[:slot].to_s
    return head :not_found unless holder.holds_one_file_in?(slot) || holder.holds_set_in?(slot)

    refusal = slot_refusal(holder, slot)
    return refuse_upload(refusal) if refusal

    keep_in_slot(holder, slot)
    redirect_to_referer
  rescue ActiveRecord::RecordInvalid => error
    stored_file = error.record
    raise unless stored_file.is_a?(StoredFile) && (stored_file.waiting_refused? || stored_file.set_refused?)

    refuse_upload(stored_file.waiting_refused? ? StoredFile.waiting_sentence(stored_file.kind) : stored_file.errors.full_messages.first)
  end

  private

  def keep_in_slot(holder, slot)
    return holder.public_send(:"add_to_#{slot}!", upload: params[:file], uploader: Current.user, label: params[:label]) if holder.holds_set_in?(slot)

    holder.public_send(:"replace_#{slot}!", upload: params[:file], uploader: Current.user)
  end

  def slot_holder
    raise NotImplementedError, "#{self.class} must define slot_holder, the record whose slot the upload fills"
  end

  # Judged from the bytes' type and the size alone; nothing is decoded, and the model sniffs again before it stores.
  def slot_refusal(holder, slot)
    file = params[:file]
    return t("direct_uploads.type_not_allowed") unless file.respond_to?(:tempfile)

    type = StoredFile.content_type_of_bytes(file.tempfile)
    kind = StoredFile.kind_for(type)
    return t("direct_uploads.type_not_allowed") unless kind&.to_sym.in?(holder.class.public_send(:"#{slot}_kinds"))
    return StoredFiles.media_unavailable_sentence(kind) if kind.in?(StoredFile::RECORDING_KINDS) && !StoredFile::MediaTools.available?

    size_refusal(holder, kind, type, file.size)
  end

  def redirect_to_referer = redirect_to(url_from(request.referer) || root_path, status: :see_other)
end
