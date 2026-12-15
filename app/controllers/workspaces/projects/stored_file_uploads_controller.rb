module Workspaces
  module Projects
    # Lexxy's direct-upload target: the browser gets a waiting stored file's ids, never the blob's. See /docs/developer/stored-files.
    class StoredFileUploadsController < RichTextUploadsController
      include WorkspaceScoped
      include ProjectScoped

      def create
        authorize Resource.new(project: @project), :create?
        super
      end

      private

      def upload_workspace = @workspace
    end
  end
end
