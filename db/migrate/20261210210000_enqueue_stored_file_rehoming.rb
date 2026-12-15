# A fork step: moves older documents' images and PDFs onto stored files, once. See /docs/developer/stored-files.
# The job is looked up by name, so replaying migrations from zero still runs after it is renamed or removed.
class EnqueueStoredFileRehoming < ActiveRecord::Migration[8.2]
  def change
    up_only do
      # Ten minutes: the deploy's old container is still serving and has no such job.
      job = "StoredFile::RehomeJob".safe_constantize
      job.set(wait: 10.minutes).perform_later if job && document_rich_text?
    end
  end

  private

  # A replay from zero has no document and no Solid Queue tables, so it enqueues nothing.
  def document_rich_text?
    select_value("SELECT 1 FROM action_text_rich_texts WHERE record_type = 'Document' LIMIT 1").present?
  end
end
