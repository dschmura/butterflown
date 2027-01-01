class AddFramingToPhotos < ActiveRecord::Migration[8.2]
  # Undone, SQLite rebuilds each table. Inside a transaction that would delete every row pointing at it.
  disable_ddl_transaction!

  def change
    add_column :photos, :framing, :string, if_not_exists: true
    add_column :memory_resources, :framing, :string, if_not_exists: true
  end
end
