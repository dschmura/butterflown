module StoredFiles
  # A video's captions, added, hidden and removed by its owner; checked and budgeted as a slot's upload is.
  # See /docs/developer/stored-files.
  class CaptionsController < ApplicationController
    include ChecksUploads

    before_action :set_video
    before_action :set_caption, only: %i[update destroy]
    rescue_from Pundit::NotAuthorizedError, with: :not_found

    def create
      authorize @video, :update?
      return not_found unless @video.captionable?

      refusal = caption_refusal
      return refuse_upload(refusal) if refusal

      @video.replace_caption!(upload: params[:file], language: params[:language], by: Current.user)
      redirect_to details_path, status: :see_other, notice: t(".added")
    end

    def update
      authorize @video, :update?
      shown = params[:shown] == "true"
      @caption.show_caption!(shown, by: Current.user, language: params[:language])
      redirect_to details_path, status: :see_other, notice: shown ? t(".shown") : t(".hidden")
    rescue StoredFile::Captions::NotCaptionable
      redirect_to details_path, status: :see_other, alert: t("stored_files.captions.refused.language")
    end

    def destroy
      authorize @video, :update?
      @caption.release!
      redirect_to details_path, status: :see_other, notice: t(".removed")
    end

    private

    def set_video
      @video = StoredFile.find_signed(params[:stored_file_id], purpose: :stored_file) or not_found
    end

    def set_caption
      @caption = @video.captions.find_by(id: params[:id]) or not_found
    end

    # Parsed here as well as in the job, so a file with nothing to show is refused while its owner is looking; the size comes first.
    def caption_refusal
      return t("stored_files.captions.refused.language") unless StoredFile::Captions::LANGUAGES.key?(params[:language])

      file = params[:file]
      return t("stored_files.captions.refused.unreadable") unless file.respond_to?(:tempfile)

      refusal = size_refusal(@video.holder, "caption", StoredFile::CaptionCleaning::CONTENT_TYPE, file.size, workspace: @video.workspace)
      return refusal if refusal

      StoredFile::CaptionCleaning.clean(file.tempfile)
      nil
    rescue StoredFile::Cleaning::Refused
      t("stored_files.captions.refused.unreadable")
    end

    def details_path = stored_file_details_path(params[:stored_file_id])

    def not_found = head(:not_found)
  end
end
