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
