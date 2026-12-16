# frozen_string_literal: true

# Shadows Active Storage's UNAUTHENTICATED direct-upload endpoint (SEC-7) and takes no file. Rich text uploads through a
# RichTextUploadsController subclass; see /docs/developer/security (Rich-Text Direct Uploads).
class DirectUploadsController < ApplicationController
  # The engine's BaseController sets ActiveStorage::Current.url_options per
  # request; the disk service needs it to mint the signed upload URL.
  include ActiveStorage::SetCurrent

  # An MD5 in base64, as the stock client sends it. Bytes are held to the declared size and checksum, so both must be usable.
  CHECKSUM = %r{\A[A-Za-z0-9+/]{22}==\z}

  rate_limit to: StoredFile::NewFileBudget::LIMIT, within: StoredFile::NewFileBudget::WINDOW, scope: StoredFile::NewFileBudget::SCOPE,
    by: -> { Current.user&.id || request.remote_ip },
    with: -> { render json: { error: t("direct_uploads.rate_limited") }, status: :too_many_requests }

  def create
    unless allowed_content_types.include?(blob_args[:content_type])
      return render json: { error: t("direct_uploads.type_not_allowed") }, status: :unprocessable_content
    end
    if blob_args[:byte_size].to_i > max_byte_size
      return render json: { error: t("direct_uploads.too_large", max: max_size_for_humans) },
                    status: :unprocessable_content
    end
    return render json: { error: t("direct_uploads.not_described") }, status: :unprocessable_content unless described?

    render json: accepted_upload_json
  end

  private

  # Nothing: rich text uploads through its project's route, which cleans what it takes.
  def allowed_content_types = []

  def max_byte_size = 0

  def described? = blob_args[:byte_size].to_s.match?(/\A\d+\z/) && blob_args[:checksum].to_s.match?(CHECKSUM)

  # Params/JSON shapes mirror ActiveStorage::DirectUploadsController exactly,
  # so the stock @rails/activestorage DirectUpload client (used by Lexxy)
  # needs no changes.
  def blob_args
    @blob_args ||= params.expect(blob: [ :filename, :byte_size, :checksum, :content_type, metadata: {} ])
                         .to_h.symbolize_keys
  end

  def accepted_upload_json = direct_upload_json(ActiveStorage::Blob.create_before_direct_upload!(**blob_args))

  def direct_upload_json(blob)
    blob.as_json(root: false, methods: :signed_id).merge(direct_upload: {
      url: blob.service_url_for_direct_upload,
      headers: blob.service_headers_for_direct_upload
    })
  end

  def max_size_for_humans
    ActiveSupport::NumberHelper.number_to_human_size(max_byte_size)
  end
end
