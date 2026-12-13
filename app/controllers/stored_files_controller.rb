# A ready stored file, for whoever its holder lets see it, and a not found for anyone else.
# See /docs/developer/stored-files.
class StoredFilesController < ApplicationController
  EXTENSIONS = { "image/jpeg" => "jpg", "image/png" => "png", "image/gif" => "gif", "image/webp" => "webp", "image/heic" => "heic",
                 "image/heif" => "heif", "image/avif" => "avif", "image/svg+xml" => "svg", "application/pdf" => "pdf",
                 "audio/mp4" => "m4a" }.freeze
  SANDBOX_POLICY = "sandbox; default-src 'none'; img-src data:; style-src 'unsafe-inline'".freeze

  skip_after_action :prevent_authenticated_html_caching
  before_action :keep_private
  before_action :set_stored_file
  rescue_from Pundit::NotAuthorizedError, with: :not_found

  def show
    authorize @stored_file

    blob = served_blob
    blob ? send_ranged(blob) : not_found
  end

  private

  # A sized copy only as the job made it: a width it never made, a PDF's, or a copy since lost, is not found rather than made now.
  def served_blob
    return @stored_file.file.blob unless params.key?(:size)

    width = StoredFile::SIZES.find { |size| size.to_s == params[:size] }
    width && @stored_file.file.variable? && @stored_file.sized(width).image&.blob
  end

  # One range gets 206 and its bytes; several get the whole file, as HTTP allows.
  def send_ranged(blob)
    response.headers["Accept-Ranges"] = "bytes"
    disposition = blob.content_type == "application/pdf" ? "attachment" : "inline"
    # Rack refuses overlapping ranges that add up past the size; asked for several, we send the whole file first.
    return send_bytes(blob.download, blob.content_type, disposition:, name: "file") if request.headers["Range"].to_s.include?(",")

    case Rack::Utils.get_byte_ranges(request.headers["Range"], blob.byte_size)
    in [] then refuse_range(blob)
    in [ range ] then send_bytes(blob.download_chunk(range), blob.content_type, disposition:, name: "file", range:, of: blob.byte_size)
    else send_bytes(blob.download, blob.content_type, disposition:, name: "file")
    end
  end

  def refuse_range(blob)
    response.headers["Content-Range"] = "bytes */#{blob.byte_size}"
    head :range_not_satisfiable
  end

  # On every answer, a refusal included.
  def keep_private
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
  end

  def set_stored_file
    @stored_file = StoredFile.where(state: "ready").find_signed(signed_id, purpose: :stored_file)
    not_found unless @stored_file
  end

  def signed_id = params[:id]

  # Written by hand, not through ActiveStorage::Streaming, which would send the file's own name and turn on ActionController::Live.
  # Sandboxed whatever its type: no stored byte may run script from this origin.
  def send_bytes(bytes, type, disposition:, name:, range: nil, of: nil)
    if range
      response.status = :partial_content
      response.headers["Content-Range"] = "bytes #{range.begin}-#{range.end}/#{of}"
    end
    response.headers["Content-Security-Policy"] = SANDBOX_POLICY
    response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition:, filename: "#{name}.#{EXTENSIONS.fetch(type, "bin")}")
    response.headers["Content-Length"] = bytes.bytesize.to_s
    response.content_type = type
    response.charset = false
    self.response_body = [ bytes ]
  end

  def not_found = head(:not_found)
end
