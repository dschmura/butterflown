class AddPhotoToMemoryResources < ActiveRecord::Migration[8.2]
  # SQLite drops a column by rebuilding the table. Inside a transaction its foreign keys stay on, and a rollback would
  # delete every mention and hide that points here.
  disable_ddl_transaction!

  def change
    add_reference :memory_resources, :photo, foreign_key: true
  end
end
