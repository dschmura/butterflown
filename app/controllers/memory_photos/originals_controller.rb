# A photo's original upload, decrypted for its contributor and nobody else: not the memory's author, an admin
# or an operator. Anyone else, or a file that won't decrypt, gets not found. See /docs/developer/memories.
module MemoryPhotos
  class OriginalsController < ApplicationController
    # It sets no-store for HTML only; an original sets its own headers.
    skip_after_action :prevent_authenticated_html_caching

    def show
      photo = MemoryResource.where(contributor: Current.user, kind: "photo").find_by(id: params[:memory_photo_id])
      return head :not_found unless photo&.photo_original&.attached?

      bytes = photo.original_bytes
      response.headers["Cache-Control"] = "private, no-store"
      response.headers["X-Content-Type-Options"] = "nosniff"
      response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(
        disposition: "attachment", filename: MemoryResource::Photo::Original.filename_for(photo.original_content_type))
      response.content_type = photo.original_content_type
      response.charset = false
      # Streamed, not buffered, so Rack::ETag has no body to digest.
      self.response_body = Enumerator.new { |out| out << bytes }
    rescue MemoryResource::Photo::Original::Unreadable
      head :not_found
    end
  end
end
