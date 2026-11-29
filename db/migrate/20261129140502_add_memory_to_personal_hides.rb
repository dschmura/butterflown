class AddMemoryToPersonalHides < ActiveRecord::Migration[8.2]
  def change
    # "Hide for me" on a whole memory: one row covers the memory and everything under it, added later too.
    # A row hides either one resource or one memory, never both.
    add_reference :personal_hides, :memory, foreign_key: { on_delete: :cascade }, index: false
    change_column_null :personal_hides, :memory_resource_id, true
    add_index :personal_hides, [ :user_id, :memory_id ], unique: true, where: "memory_id IS NOT NULL"
    add_index :personal_hides, :memory_id
    add_check_constraint :personal_hides, "(memory_id IS NULL) <> (memory_resource_id IS NULL)", name: "personal_hides_one_target"
  end
end
