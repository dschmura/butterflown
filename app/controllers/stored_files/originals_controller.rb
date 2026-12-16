module StoredFiles
  # A stored file's original, decrypted, for whoever its holder gives it to, and always as a download.
  # See /docs/developer/stored-files.
  class OriginalsController < StoredFilesController
    # Each request decrypts to temporary disk, up to a second copy of a large file, before its first byte goes out.
    rate_limit to: 20, within: 3.minutes, scope: "stored_file_originals", by: -> { Current.user&.id || request.remote_ip }, only: :show,
      with: -> { render plain: t("stored_files.originals.rate_limited"), status: :too_many_requests }

    def show
      authorize @stored_file, :original?

      send_tempfile(@stored_file.opened_original, @stored_file.original_content_type.presence || "application/octet-stream", disposition: "attachment", name: "original")
    rescue StoredFile::Original::Unreadable => error
      Rails.logger.warn("The original of stored file #{@stored_file.id} does not open: #{error.message}")
      not_found
    end

    private

    def signed_id = params[:stored_file_id]
  end
end
