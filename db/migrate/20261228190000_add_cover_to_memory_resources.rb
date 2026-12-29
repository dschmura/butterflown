class AddCoverToMemoryResources < ActiveRecord::Migration[8.2]
  # SQLite drops a column by rebuilding the table. Inside a transaction its foreign keys stay on, and a rollback would
  # delete every mention and hide that points here.
  disable_ddl_transaction!

  def change
    add_column :memory_resources, :cover, :boolean, null: false, default: false
    add_index :memory_resources, :memory_id, unique: true, where: "cover", name: "index_memory_resources_on_one_cover"
  end
end
