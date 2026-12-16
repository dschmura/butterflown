class Identity
  # Assumes every stored file the model holds is this original. See /docs/developer/stored-files.
  module StoredOriginal
    def cropper_url(&attachment_url)
      file = ready_original_file
      file ? Rails.application.routes.url_helpers.stored_file_path(file.signed_id(purpose: :stored_file)) : super
    end

    private

    def original_workspace = nil

    def assign_image_original(file) = @incoming_original = file

    def original_file = model.stored_files.order(:id).last

    def ready_original_file = original_file&.then { |file| file if file.state == "ready" }

    def apply_crop_metadata(raw)
      coords = safe_parse_coordinates(raw)
      return @incoming_crop = coords if @incoming_original
      return super unless coords && (file = original_file)

      file.update!(edits: file.edits.to_h.merge("crop" => coords))
    end

    def save_result
      return super unless @incoming_original

      stored_file = StoredFile.new(holder: model, uploader: original_uploader, workspace: original_workspace, kind: "image", state: "processing",
                                   edits: @incoming_crop ? { "crop" => @incoming_crop } : {})
      refusal = refused_original(stored_file)
      return refusal if refusal

      result = storing_original(stored_file) { super() }
      StoredFile.current_transaction.after_commit { release_before(stored_file) } if result.success?
      result
    end

    # Its own savepoint, so a refused save keeps no original when a caller's transaction goes on to commit.
    # Storage can refuse the bytes once the outermost transaction has committed, so the new file is released and the refusal raised.
    def storing_original(stored_file)
      result = nil
      model.transaction(requires_new: true) do
        stored_file.save!
        stored_file.seal_upload!(@incoming_original) { stored_file.release_unstored }
        StoredFile::ProcessJob.perform_later(stored_file, stored_file.revision)
        result = yield
        raise ActiveRecord::Rollback unless result.success?
      end
      result
    rescue StandardError
      stored_file.release_unstored
      raise
    end

    # Only once the new original is stored, and never one a later upload made meanwhile.
    def release_before(stored_file)
      model.stored_files.where(id: ...stored_file.id).order(:id).each(&:release!)
      image_original.purge
    end

    # Runs before any blob is written or earlier original released.
    def refused_original(stored_file)
      return refused(:invalid) unless %i[read content_type size].all? { |reader| @incoming_original.respond_to?(reader) }
      return refused(:invalid) unless StoredFile.kind_of_type(@incoming_original.content_type) == "image" && StoredFile::Cleaning.image_bytes?(@incoming_original)

      limit = stored_file.limit_for(:size)
      refused(:less_than_or_equal_to, count: ActiveSupport::NumberHelper.number_to_human_size(limit)) if @incoming_original.size > limit
    end

    def refused(type, **options)
      Result.new(success: false, error: :invalid, error_message: ActiveModel::Error.new(model, image_original.name, type, **options).full_message)
    end

    def purge_images_on_commit
      super
      held_ids = model.stored_files.order(:id).ids
      StoredFile.current_transaction.after_commit { model.stored_files.where(id: held_ids).order(:id).each(&:release!) }
    end
  end
end
