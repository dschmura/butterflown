module StoredFiles
  # A stored file's original, decrypted, for whoever its holder gives it to, and always as a download.
  # See /docs/developer/stored-files.
  class OriginalsController < StoredFilesController
    def show
      authorize @stored_file, :original?

      send_tempfile(opened_original, @stored_file.original_content_type.presence || "application/octet-stream", disposition: "attachment", name: "original")
    rescue StoredFile::Original::Unreadable => error
      Rails.logger.warn("The original of stored file #{@stored_file.id} does not open: #{error.message}")
      not_found
    end

    private

    # Sealed bytes are fetched to a file and opened piece by piece into another, so the original is never one String.
    def opened_original
      raise StoredFile::Original::Unreadable, "no original attached" unless @stored_file.original.attached?

      opened = nil
      @stored_file.original.open { |sealed| opened = StoredFile::Original.decrypt_file(sealed, stored_file_id: @stored_file.id) }
      opened
    # Opening checks the stored bytes against their checksum first: a changed original is unreadable either way.
    rescue ActiveStorage::IntegrityError
      raise StoredFile::Original::Unreadable, "changed in storage"
    end

    def signed_id = params[:stored_file_id]
  end
end
