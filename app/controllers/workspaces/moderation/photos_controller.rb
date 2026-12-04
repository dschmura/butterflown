module Workspaces
  module Moderation
    # A photo an item is about, for the admins whose queue shows that item, even while hidden or shared with a few:
    # they can't decide what they can't see. Anyone else finds nothing. See /docs/developer/moderation.
    class PhotosController < ApplicationController
      include WorkspaceScoped

      skip_after_action :prevent_authenticated_html_caching

      def show
        resource = MemoryResource.joins(:memory).where(memories: { workspace_id: @workspace.id }).find_by(id: params[:id])
        item = resource && items_about(resource).find { |candidate| policy(candidate).review? }
        return head(:not_found) unless resource&.kind_photo? && resource.ready_to_serve? && item

        authorize item, :review?
        send_photo(resource)
      end

      private

      # A flag on the photo or on its whole memory, or a request about the photo; only one the reader may review counts.
      def items_about(resource)
        Flag.where(workspace: @workspace, flaggable: resource).or(Flag.where(workspace: @workspace, flaggable: resource.memory)).to_a +
          RemovalRequest.where(workspace: @workspace, memory_resource: resource).to_a
      end

      def send_photo(resource)
        response.headers["Cache-Control"] = "private, no-store"
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "inline", filename: resource.photo.filename.to_s)
        response.content_type = "image/jpeg"
        response.charset = false
        bytes = resource.photo.download
        self.response_body = Enumerator.new { |out| out << bytes }
      end
    end
  end
end
