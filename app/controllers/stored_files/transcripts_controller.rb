module StoredFiles
  # A recording's transcript, written by its owner or filled from one of its captions. See /docs/developer/stored-files.
  class TranscriptsController < ApplicationController
    rescue_from Pundit::NotAuthorizedError, with: :not_found

    def update
      @stored_file = StoredFile.find_signed(params[:stored_file_id], purpose: :stored_file) or return not_found
      authorize @stored_file
      return not_found unless @stored_file.recording?

      params.key?(:caption_id) ? fill : write
    rescue StoredFile::Transcript::NotTranscribable
      not_found
    rescue ActiveRecord::RecordInvalid
      render "stored_files/details/show", status: :unprocessable_content
    end

    private

    def write
      @stored_file.write_transcript!(params.expect(stored_file: [ :transcript ])[:transcript], by: Current.user)
      redirect_to details_path, status: :see_other, notice: t("stored_files.transcripts.update.saved")
    end

    def fill
      caption = @stored_file.captions.find_by(id: params[:caption_id]) or return not_found
      @stored_file.fill_transcript!(caption, by: Current.user)
      redirect_to details_path, status: :see_other, notice: t("stored_files.transcripts.update.filled")
    end

    def details_path = stored_file_details_path(params[:stored_file_id])

    def not_found = head(:not_found)
  end
end
