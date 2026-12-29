# How a photo goes out, once the controller has asked whether it may: kept by no cache, never sniffed for a type.
# See /docs/developer/memories.
module SendsPhotos
  extend ActiveSupport::Concern

  # What a page asks for where it shows a photo small: `memory_photo_path(photo, size: "small")`.
  SMALL = "small"

  private

  # A plain name unless given one: the file's own could say who uploaded it, and an anonymous author must stay unnamed.
  def send_photo(image, filename: "photo.jpg")
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "inline", filename: filename)
    response.content_type = "image/jpeg"
    response.charset = false
    # Streamed, not buffered, so Rack::ETag has no body to digest: a photo carries no validator a cache could keep.
    bytes = params[:size] == SMALL ? ::Photo::SmallCopy.new(image).download : image.download
    self.response_body = Enumerator.new { |out| out << bytes }
  end
end
