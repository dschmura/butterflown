class StoredFile::RehomeOriginalsJob < ApplicationJob
  queue_as :low

  BATCH_SIZE = 100
  PASS_WAIT = StoredFile::RehomeJob::PASS_WAIT
  ORIGINALS = { User.polymorphic_name => "avatar_original", Workspace.polymorphic_name => "logo_original" }.freeze

  class NotRehomed < StandardError; end

  def self.legacy_originals = ORIGINALS.map { |record_type, name| ActiveStorage::Attachment.where(record_type:, name:) }.reduce(:or)

  def self.legacy_originals_remaining = legacy_originals.count

  def perform(cursor = nil, pass_waiting = false)
    batch = self.class.legacy_originals.where(id: (cursor.to_i + 1)..).order(:id).limit(BATCH_SIZE).to_a
    pass_waiting = batch.map { |attachment| rehome_original(attachment) }.any? || pass_waiting
    if batch.size == BATCH_SIZE then self.class.perform_later(batch.last.id, pass_waiting)
    elsif pass_waiting then self.class.set(wait: PASS_WAIT).perform_later
    end
  end

  private

  # Returns true while the pass must wait.
  def rehome_original(attachment)
    stored_file = attachment.record.transaction { held_original(attachment) || create_stored_original(attachment) }
    case stored_file.state
    when "ready"
      attachment.purge
      false
    when "failed"
      Rails.error.report(NotRehomed.new("its stored file #{stored_file.id} failed: #{stored_file.failure}"), context: { attachment_id: attachment.id })
      false
    else true
    end
  rescue StandardError => error
    Rails.error.report(error, context: { attachment_id: attachment.id })
    false
  end

  # One made from this attachment on an earlier pass, retried in place after a transient failure, or a new upload's,
  # which supersedes an attachment its save did not purge.
  def held_original(attachment)
    held = attachment.record.stored_files.order(:id).last
    held.retry_rehoming(attachment.blob) if held&.rehomed_from?(attachment.blob)
    held
  end

  # An avatar is its user's own picture; nobody recorded which admin uploaded a logo, so its original goes to nobody.
  def create_stored_original(attachment)
    holder = attachment.record
    blob = attachment.blob
    bytes = StringIO.new(blob.download)
    raise NotRehomed, "its bytes are not an image" unless StoredFile::Cleaning.image_bytes?(bytes)

    crop = blob.metadata["crop"]
    stored_file = StoredFile.create!(holder:, uploader: (holder if holder.is_a?(User)), workspace: (holder if holder.is_a?(Workspace)),
                                     kind: "image", state: "processing", edits: crop.is_a?(Hash) ? { "crop" => crop } : {},
                                     details: { "rehomed_from_blob_id" => blob.id },
                                     upload: { io: bytes, filename: "upload", content_type: blob.content_type,
                                               identify: false, metadata: { identified: true, analyzed: true } })
    StoredFile::ProcessJob.perform_later(stored_file, stored_file.revision)
    stored_file
  end
end
