# A file re-homed from before stored files has no known uploader. See /docs/developer/stored-files.
class AllowStoredFilesWithoutUploader < ActiveRecord::Migration[8.2]
  def change
    change_column_null :stored_files, :uploader_id, true
  end
end
