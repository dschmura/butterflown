# The only way a memory photo reaches a browser: every request asks MemoryResource.visible_to, so a hide or
# withdrawal takes effect at once. Stock blob URLs check nothing. See /docs/developer/memories.
class MemoryPhotosController < ApplicationController
  def show
    resource = MemoryResource.visible_to(Current.user).find_by(id: params[:id])
    return head :not_found unless resource&.ready_to_serve?

    send_data resource.photo.download, type: resource.photo.content_type, disposition: :inline, filename: resource.photo.filename.to_s
  end
end
