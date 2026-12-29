class AddAuthorWasThereToMemories < ActiveRecord::Migration[8.2]
  # SQLite drops a column by rebuilding the table. Inside a transaction its foreign keys stay on, and a rollback would
  # delete everything that points at a memory.
  disable_ddl_transaction!

  def change
    add_column :memories, :author_was_there, :boolean, null: false, default: true
  end
end
