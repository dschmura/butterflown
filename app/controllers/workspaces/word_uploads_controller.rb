module Workspaces
  # Images, PDFs, audio and video for a memory's or a comment's words, from someone who may post or reflect in this community.
  # See /docs/developer/memories.
  class WordUploadsController < RichTextUploadsController
    include WorkspaceScoped

    def create
      authorize @workspace, :upload_into_words?
      super
    end

    private

    def upload_workspace = @workspace

    # Up to the longer limit for someone the site admins said yes to; past the usual one, the upload takes that permission.
    def file_type_size
      usual = super
      usual && longer_video ? [ usual, LongerVideos.bytes ].max : usual
    end

    def create_stored_file(kind)
      super.tap do |stored_file|
        longer_video.use_for!(stored_file) if longer_video && blob_args[:byte_size].to_i > @workspace.file_limit(:video, :size)
      end
    end

    def longer_video
      return unless StoredFile.file_type_for(blob_args[:content_type]) == :video

      @longer_video ||= LongerVideoRequest.usable_by(Current.user, @workspace)
    end

    # The editor shows this until the memory is saved. A file's own name is never kept, so it says what the file is.
    def accepted_upload_json
      super.tap { |json| json[:filename] = shown_as(json[:content_type]) || json[:filename] }
    end

    def shown_as(content_type)
      case StoredFile.kind_for(content_type)
      when "audio" then t("workspaces.memories.editor.shown_as.audio")
      when "pdf" then t("workspaces.memories.editor.shown_as.pdf")
      when "video" then t("workspaces.memories.editor.shown_as.video")
      end
    end
  end
end
