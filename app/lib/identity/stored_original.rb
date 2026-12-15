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

      blob = uploaded_blob
      result = nil
      model.transaction do
        result = store_original(stored_file, blob)
        result = super if result.success?
        raise ActiveRecord::Rollback unless result.success?
      end
      result.success? ? image_original.purge : blob.purge
      result
    end

    # Runs before any blob is written or earlier original released.
    def refused_original(stored_file)
      return refused(:invalid) unless %i[read content_type size].all? { |reader| @incoming_original.respond_to?(reader) }
      return refused(:invalid) unless StoredFile::Cleaning.image_bytes?(@incoming_original)

      limit = stored_file.limit_for(:size)
      refused(:less_than_or_equal_to, count: ActiveSupport::NumberHelper.number_to_human_size(limit)) if @incoming_original.size > limit
    end

    def refused(type, **options)
      Result.new(success: false, error: :invalid, error_message: ActiveModel::Error.new(model, image_original.name, type, **options).full_message)
    end

    # Under a neutral name, and never analyzed here: the job is what opens its bytes.
    def uploaded_blob
      ActiveStorage::Blob.create_and_upload!(io: @incoming_original, filename: "upload", content_type: @incoming_original.content_type,
                                             identify: false, metadata: { identified: true, analyzed: true })
    end

    def store_original(stored_file, blob)
      earlier = model.stored_files.order(:id).to_a
      stored_file.upload = blob
      unless stored_file.save
        return Result.new(success: false, error: :invalid, error_message: stored_file.errors.full_messages.to_sentence)
      end

      earlier.each(&:release!)
      StoredFile::ProcessJob.perform_later(stored_file, stored_file.revision)
      Result.new(success: true)
    end

    def purge_images
      super
      model.stored_files.order(:id).each(&:release!)
    end
  end
end
