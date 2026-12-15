module StoredFiles
  # A stored file's original, decrypted, for whoever its holder gives it to, and always as a download.
  # See /docs/developer/stored-files.
  class OriginalsController < StoredFilesController
    def show
      authorize @stored_file, :original?

      bytes = StoredFile::Original.decrypt(@stored_file.original.download, stored_file_id: @stored_file.id)
      send_bytes(bytes, @stored_file.original_content_type.presence || "application/octet-stream", disposition: "attachment", name: "original")
    rescue StoredFile::Original::Unreadable => error
      Rails.logger.warn("The original of stored file #{@stored_file.id} does not open: #{error.message}")
      not_found
    end

    private

    def signed_id = params[:stored_file_id]
  end
end
