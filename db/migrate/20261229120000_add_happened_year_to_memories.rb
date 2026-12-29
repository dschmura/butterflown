# The year a memory happened, on its own and not encrypted, so memories can be found and put in order by it.
class AddHappenedYearToMemories < ActiveRecord::Migration[8.2]
  # In a transaction, rolling back would delete rows in other tables. See /docs/developer/releasing.
  disable_ddl_transaction!

  # if_not_exists: stopped between the two, it can be run again.
  def change
    add_column :memories, :happened_year, :integer, if_not_exists: true
    add_index :memories, [ :workspace_id, :happened_year ], if_not_exists: true
  end
end
