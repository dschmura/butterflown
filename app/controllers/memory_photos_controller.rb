# The only way a memory photo reaches a browser: every request asks MemoryResource.visible_to, so a hide or
# withdrawal takes effect at once. Stock blob URLs refuse memory photos. See /docs/developer/memories.
class MemoryPhotosController < ApplicationController
  include JoiningGate
  include SendsPhotos

  # It sets no-store for HTML only; a photo sets its own headers, whatever the format.
  skip_after_action :prevent_authenticated_html_caching

  def show
    resource = MemoryResource.visible_to(Current.user).find_by(id: params[:id])
    # A member still joining sees no photo of that community, as they see no page of it: one answer for both.
    return head :not_found unless resource&.ready_to_serve? && !joining_unfinished_in?(resource.memory.workspace)

    send_photo(resource.image, framing: resource.framing)
  end
end
