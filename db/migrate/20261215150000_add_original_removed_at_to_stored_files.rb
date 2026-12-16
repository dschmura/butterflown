class AddOriginalRemovedAtToStoredFiles < ActiveRecord::Migration[8.2]
  def change
    add_column :stored_files, :original_removed_at, :datetime
  end
end
