# A ready stored file, for whoever its holder lets see it, and a not found for anyone else.
# See /docs/developer/stored-files.
class StoredFilesController < ApplicationController
  EXTENSIONS = { "image/jpeg" => "jpg", "image/png" => "png", "image/gif" => "gif", "image/webp" => "webp", "image/heic" => "heic",
                 "image/heif" => "heif", "image/avif" => "avif", "image/svg+xml" => "svg", "application/pdf" => "pdf",
                 "audio/mp4" => "m4a", "audio/mpeg" => "mp3", "audio/aac" => "aac", "audio/x-wav" => "wav", "audio/x-aiff" => "aiff",
                 "audio/flac" => "flac", "audio/ogg" => "ogg", "audio/webm" => "webm", "audio/opus" => "opus", "audio/amr" => "amr",
                 "video/mp4" => "mp4", "video/quicktime" => "mov", "video/x-m4v" => "m4v", "video/webm" => "webm",
                 "video/x-matroska" => "mkv", "application/x-matroska" => "mkv",
                 "text/vtt" => "vtt", "application/x-subrip" => "srt", "text/plain" => "txt" }.freeze
  CHUNK_BYTES = 1.megabyte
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
    return @stored_file.animation.attachment&.blob if params.key?(:animation)
    return @stored_file.file.blob unless params.key?(:size)

    width = StoredFile::SIZES.find { |size| size.to_s == params[:size] }
    width && @stored_file.file.variable? && @stored_file.sized(width).image&.blob
  end

  # One range gets 206 and its bytes; several get the whole file, as HTTP allows.
  def send_ranged(blob)
    response.headers["Accept-Ranges"] = "bytes"
    disposition = blob.content_type == "application/pdf" ? "attachment" : "inline"
    # Rack refuses overlapping ranges that add up past the size; asked for several, we send the whole file first.
    return send_blob(blob, disposition:) if request.headers["Range"].to_s.include?(",")

    case Rack::Utils.get_byte_ranges(request.headers["Range"], blob.byte_size)
    in [] then refuse_range(blob)
    in [ range ] then send_blob(blob, disposition:, range:)
    else send_blob(blob, disposition:)
    end
  end

  # Straight from storage a piece at a time, so a large file or range is never one String.
  def send_blob(blob, disposition:, range: nil)
    length = range ? range.size : blob.byte_size
    if range
      response.status = :partial_content
      response.headers["Content-Range"] = "bytes #{range.begin}-#{range.end}/#{blob.byte_size}"
    end
    set_file_headers(blob.content_type, length, disposition:, name: "file")
    self.response_body = Enumerator.new do |yielder|
      if range
        range.step(CHUNK_BYTES) { |from| yielder << blob.download_chunk(from..[ from + CHUNK_BYTES - 1, range.end ].min) }
      else
        blob.download { |piece| yielder << piece }
      end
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
  def send_bytes(bytes, type, disposition:, name:)
    set_file_headers(type, bytes.bytesize, disposition:, name:)
    self.response_body = [ bytes ]
  end

  # The tempfile loses its name before a byte is sent, so a killed worker leaves no plaintext on disk.
  def send_tempfile(tempfile, type, disposition:, name:)
    tempfile.flush
    tempfile.unlink
    set_file_headers(type, tempfile.size, disposition:, name:)
    pieces = Enumerator.new do |yielder|
      tempfile.rewind
      yielder << tempfile.read(CHUNK_BYTES) until tempfile.eof?
    end
    self.response_body = Rack::BodyProxy.new(pieces) { tempfile.close }
  end

  def set_file_headers(type, length, disposition:, name:)
    response.headers["Content-Security-Policy"] = SANDBOX_POLICY
    response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition:, filename: "#{name}.#{EXTENSIONS.fetch(type, "bin")}")
    response.headers["Content-Length"] = length.to_s
    response.content_type = type
    response.charset = false
  end

  def not_found = head(:not_found)
end
