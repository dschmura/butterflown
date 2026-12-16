module Workspaces
  # Images, PDFs and audio for a memory's or a comment's words, from someone who may post or reflect in this community.
  # See /docs/developer/memories.
  class WordUploadsController < RichTextUploadsController
    include WorkspaceScoped

    def create
      authorize @workspace, :upload_into_words?
      super
    end

    private

    def upload_workspace = @workspace
  end
end
