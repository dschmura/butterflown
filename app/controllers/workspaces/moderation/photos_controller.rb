module Workspaces
  module Moderation
    # A photo an open item is about, for the admins whose queue shows it, even while hidden or shared with a few:
    # they can't decide what they can't see. Anyone else finds nothing. See /docs/developer/moderation.
    class PhotosController < ApplicationController
      include WorkspaceScoped
      include SendsPhotos

      # Generous for a page of photos; a scraper waits.
      PHOTOS_AN_HOUR = 600

      skip_after_action :prevent_authenticated_html_caching

      rate_limit to: PHOTOS_AN_HOUR, within: 1.hour, scope: "moderation_photos", name: "moderation_photos", by: -> { Current.user.id },
        with: -> { head :too_many_requests }

      def show
        resource = MemoryResource.joins(:memory).where(memories: { workspace_id: @workspace.id }).find_by(id: params[:id])
        item = resource&.open_item_reviewed_by(Current.user)
        return head(:not_found) unless resource&.kind_photo? && resource.ready_to_serve? && item

        authorize item, :review?
        send_photo(resource.image, framing: resource.framing)
      end
    end
  end
end
