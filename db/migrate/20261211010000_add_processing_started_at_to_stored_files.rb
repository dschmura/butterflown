# When the current processing attempt started; nil before the first and between retries. See /docs/developer/stored-files.
class AddProcessingStartedAtToStoredFiles < ActiveRecord::Migration[8.2]
  def change
    add_column :stored_files, :processing_started_at, :datetime
  end
end
