# Clears uploads and embeds nobody kept and unsticks files a crash left behind. See /docs/developer/stored-files.
class StoredFilesSweepJob < ApplicationJob
  queue_as :low

  def perform
    swept(unclaimed, &:sweep_unclaimed)
    swept(Embed.unclaimed, &:sweep_unclaimed)
    swept(StoredFile.stuck, &:sweep_stuck)
    swept(StoredFile.where(state: "ready", updated_at: ...StoredFile::Processing::STUCK_AFTER.ago).joins(:upload_attachment)) { |stored_file| stored_file.upload.purge }
    swept(StoredFile.refused_upload_left.joins(:upload_attachment), &:sweep_refused_upload)
  end

  private

  def unclaimed = StoredFile.where(state: "waiting", holder_id: nil, created_at: ...StoredFiles.config.sweep_after.ago)

  # One row's failure is reported and the rest carry on. Blobs a crashed run never attached are UnattachedBlobsSweepJob's.
  def swept(rows)
    rows.find_each do |row|
      yield row
    rescue StandardError => error
      Rails.error.report(error, handled: true, context: { "#{row.model_name.singular}_id": row.id, job: self.class.name })
    end
  end
end
