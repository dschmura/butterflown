class IndexStoredFilesOriginalKeyFingerprint < ActiveRecord::Migration[8.2]
  def change
    add_index :stored_files, :original_key_fingerprint
  end
end
