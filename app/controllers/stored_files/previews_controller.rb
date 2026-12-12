module StoredFiles
  # A waiting file's raw upload, to its uploader alone, so the editor can draw it before the document is saved.
  # See /docs/developer/stored-files.
  class PreviewsController < StoredFilesController
    def show
      authorize @stored_file, :preview?
      return redirect_to(stored_file_path(params[:stored_file_id])) if @stored_file.state == "ready"

      bytes, type = @stored_file.preview_upload
      return not_found unless bytes

      send_bytes(bytes, type, disposition: "inline", name: "file")
    end

    private

    def signed_id = params[:stored_file_id]

    def set_stored_file
      @stored_file = StoredFile.where(state: %w[waiting processing ready]).find_signed(signed_id, purpose: :stored_file)
      not_found unless @stored_file
    end
  end
end
