module StoredFiles
  # An image a video's owner uploads as its poster, checked and budgeted as a slot's upload is. See /docs/developer/stored-files.
  class PostersController < ApplicationController
    include UploadsToSlot

    rescue_from Pundit::NotAuthorizedError, with: :not_found

    def create
      video = StoredFile.find_signed(params[:stored_file_id], purpose: :stored_file) or return not_found
      authorize video, :update?
      return not_found unless video.kind == "video" && video.state == "ready"

      refusal = poster_refusal(video)
      return refuse_slot_upload(refusal) if refusal

      video.replace_poster!(upload: params[:file], uploader: Current.user)
      redirect_to stored_file_details_path(params[:stored_file_id]), status: :see_other, notice: t(".uploaded")
    end

    private

    # An image by its bytes, within the video's own workspace's image limits (an SVG within its own too); the job checks again.
    def poster_refusal(video)
      file = params[:file]
      return t("direct_uploads.type_not_allowed") unless file.respond_to?(:tempfile)

      type = StoredFile.content_type_of_bytes(file.tempfile)
      return t("direct_uploads.type_not_allowed") unless StoredFile.kind_of_type(type) == "image"

      size_refusal(video.holder, "image", type, file.size, workspace: video.workspace)
    end

    def not_found = head(:not_found)
  end
end
