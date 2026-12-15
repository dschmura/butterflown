# Included into Active Storage's stock blob and representation controllers: a stored file's blobs are not found there, a
# non-image a rich text embeds is not found either, and an embedded image goes out only as a stripping representation. See /docs/developer/stored-files.
module RefusesStoredFileBlobs
  extend ActiveSupport::Concern

  included do
    representing = private_method_defined?(:set_representation)
    # Refused before the stock controller processes a variant, so a refusal never makes one.
    skip_before_action :set_representation if representing
    before_action :refuse_stored_file_blob
    before_action :set_representation if representing
  end

  private

  def refuse_stored_file_blob
    sources = blob_and_sources
    return head(:not_found) if ActiveStorage::Attachment.exists?(blob_id: sources, record_type: "StoredFile")
    return head(:not_found) if embedded_non_image?(sources)
    return unless embedded_image?(sources)
    # The stock proxy caches forever and publicly, and the base app never links it, so only the redirect serves these.
    return head(:not_found) if proxied? || !stripping_representation?

    @blob.filename = "file#{@blob.filename.extension_with_delimiter}"
  end

  def proxied? = is_a?(ActiveStorage::Blobs::ProxyController) || is_a?(ActiveStorage::Representations::ProxyController)

  # The blob, and when it is a variant's image, the blob that variant was made from.
  def blob_and_sources
    variants = ActiveStorage::Attachment.where(blob_id: @blob.id, record_type: "ActiveStorage::VariantRecord").select(:record_id)
    [ @blob.id, *ActiveStorage::VariantRecord.where(id: variants).pluck(:blob_id) ]
  end

  # An image a rich text embeds as a bare blob, from before stored files: it may still carry GPS until it is re-homed.
  def embedded_image?(sources)
    ActiveStorage::Attachment.joins(:blob).where(blob_id: sources, record_type: "ActionText::RichText", name: "embeds")
      .where("active_storage_blobs.content_type LIKE 'image/%'").exists?
  end

  def embedded_non_image?(sources)
    ActiveStorage::Attachment.joins(:blob).where(blob_id: sources, record_type: "ActionText::RichText", name: "embeds")
      .where("COALESCE(active_storage_blobs.content_type, '') NOT LIKE 'image/%'").exists?
  end

  def stripping_representation?
    return false if params[:variation_key].blank?

    ActiveStorage::Variation.decode(params[:variation_key]).transformations.deep_symbolize_keys.dig(:saver, :strip) == true
  rescue ActiveSupport::MessageVerifier::InvalidSignature
    false
  end
end
