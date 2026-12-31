module StoredFiles
  # Takes the bytes of a file the editor has already declared, and seals them before they are stored. See /docs/developer/stored-files.
  class UploadsController < ApplicationController
    # Three sends for each file the budget allows; the client sends once, so retries fit and a loop of refused sends stops.
    SENDS_LIMIT = StoredFile::NewFileBudget::LIMIT * 3

    # The upload client sends no token with a PUT; the signed address, good for its uploader alone, stands in for one.
    skip_forgery_protection
    rate_limit to: SENDS_LIMIT, within: StoredFile::NewFileBudget::WINDOW, scope: "stored_file_uploads", by: -> { Current.user&.id || request.remote_ip },
      with: -> { head :too_many_requests }
    rescue_from Pundit::NotAuthorizedError, ActiveRecord::RecordNotFound, with: :not_found
    rescue_from StoredFile::Sealing::NotAwaitingUpload, with: -> { head :conflict }
    rescue_from StoredFile::DeclaredUpload::TooLarge, with: -> { head :content_too_large }
    rescue_from StoredFile::DeclaredUpload::Mismatched, with: -> { head :unprocessable_content }
    rescue_from Workspace::Storage::Full, with: -> { head :insufficient_storage }

    def update
      declared = StoredFile::DeclaredUpload.from_token(params[:token]) or return not_found
      stored_file = StoredFile.find(declared.stored_file_id)
      authorize stored_file, :upload?
      return head(:conflict) unless stored_file.awaiting_upload?
      return head(:content_too_large) if stated_length > declared.byte_size

      declared.received(request.body) { |plain| stored_file.receive_upload!(plain) }
      head :no_content
    end

    private

    # Read from the header: request.content_length reads a chunked body whole into memory to measure it.
    def stated_length = request.get_header("CONTENT_LENGTH").to_i

    # Nothing is saved to return to: the address takes a PUT alone, and its token stays out of the session.
    def request_authentication = head(:unauthorized)

    def not_found = head(:not_found)
  end
end
