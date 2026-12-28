# What an author says about the whole memory. All optional, and encrypted by the model.
class AddTitleWhenAndWhereToMemories < ActiveRecord::Migration[8.2]
  # In a transaction, rolling back would delete rows in other tables. See /docs/developer/releasing.
  disable_ddl_transaction!

  def change
    add_column :memories, :title, :string
    add_column :memories, :happened, :string
    add_column :memories, :place, :string
  end
end
