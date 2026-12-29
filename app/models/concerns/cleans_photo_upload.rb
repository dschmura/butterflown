# A record holding one photo: its upload is cleaned before anything is stored, and the exact original is kept
# encrypted for its owner alone. See /docs/developer/memories.
module CleansPhotoUpload
  extend ActiveSupport::Concern

  # Which attachment is cleaned, which keeps the original, whose it is, and where the time of cleaning goes.
  Columns = Data.define(:image, :original, :owner_id, :cleaned_at)

  included do
    class_attribute :photo_columns, instance_accessor: false
    validate :photo_cleaned, :original_kept_by_cleaning
  end

  class_methods do
    # Before validation, so the raw upload is replaced before its blob is ever uploaded or saved.
    def cleans_photo(image, original:, owner_id:, cleaned_at:, **conditions)
      self.photo_columns = Columns.new(image:, original:, owner_id:, cleaned_at:)
      before_validation :clean_the_upload, **conditions
    end
  end

  # The exact upload, decrypted. Raises Original::Unreadable for a file changed or not encrypted by this app.
  def original_bytes = MemoryResource::Photo::Original.decrypt(sealed_original.download, owner_id: photo_owner_id)

  # Its owner's account deleted: the cleaned photo stays credited, the original goes.
  def let_the_original_go!
    sealed_original.purge_later if sealed_original.attached?
    update_columns(original_content_type: nil, original_key_fingerprint: nil)
  end

  private

  def photo_columns = self.class.photo_columns

  def sealed_original = public_send(photo_columns.original)

  def photo_owner_id = public_send(photo_columns.owner_id)

  def clean_the_upload
    change = attachment_changes[photo_columns.image.to_s]
    return if change.nil? || @cleaned_upload.equal?(change.attachable)

    upload = MemoryResource::Photo::Cleaning.upload_of(change.attachable)
    # Not copied, sniffed or measured: the size validation refuses it by its declared size, with its own message.
    return @photo_refusal = nil if over_the_size_limit?(upload)

    cleaned = clean_or_refuse(upload)
    @photo_refusal ||= upload ? (:not_cleaned unless cleaned) : :must_be_uploaded
    return if @photo_refusal

    keep_the_cleaned(cleaned, upload)
    keep_the_original(upload)
  end

  def keep_the_cleaned(cleaned, upload)
    @cleaned_upload = { io: StringIO.new(cleaned), filename: MemoryResource::Photo::Cleaning.jpeg_name(upload[:filename]), content_type: "image/jpeg" }
    public_send(:"#{photo_columns.image}=", @cleaned_upload)
    self[photo_columns.cleaned_at] = Time.current
  end

  # Only once cleaning has taken it, encrypted in memory: no plaintext reaches storage or a file of ours.
  def keep_the_original(upload)
    sealing = MemoryResource::Photo::Original
    upload[:io].rewind
    @kept_original = { io: StringIO.new(sealing.encrypt(upload[:io].read, owner_id: photo_owner_id)), **sealing::STORED_AS }
    public_send(:"#{photo_columns.original}=", @kept_original)
    self.original_content_type = MemoryResource::Photo::Cleaning.sniffed_type(upload)
    self.original_key_fingerprint = sealing.fingerprint(sealing.key)
  end

  def clean_or_refuse(upload)
    @photo_refusal = nil
    upload && MemoryResource::Photo::Cleaning.clean(upload)
  rescue MemoryResource::Photo::Cleaning::TooLarge
    @photo_refusal = :too_large
    nil
  end

  def over_the_size_limit?(upload)
    upload.present? && upload[:io].respond_to?(:size) && upload[:io].size >= MemoryResource::Photo::MAX_BYTES
  end

  def photo_cleaned
    errors.add(photo_columns.image, @photo_refusal) if @photo_refusal
  end

  # Nothing but the encrypted copy cleaning makes, so no caller can attach a plaintext original.
  def original_kept_by_cleaning
    change = attachment_changes[photo_columns.original.to_s]
    errors.add(photo_columns.original, :not_allowed) if change && !change.attachable.equal?(@kept_original)
  end
end
