class CreateMemoryLinks < ActiveRecord::Migration[8.2]
  def change
    # One memory following another in the same community. A row, not a column on memories, so a link its upstream
    # author removed stays as the record that refuses that pair again. Ids only: never an author or a credit.
    create_table :memory_links do |t|
      t.references :workspace, null: false, foreign_key: true
      t.references :downstream, null: false, foreign_key: { to_table: :memories, on_delete: :cascade }, index: false
      t.references :upstream, null: false, foreign_key: { to_table: :memories, on_delete: :cascade }
      t.datetime :removed_at
      t.timestamps
    end
    add_index :memory_links, [ :downstream_id, :upstream_id ], unique: true
    # A memory follows one upstream at most, among the links still standing.
    add_index :memory_links, :downstream_id, unique: true, where: "removed_at IS NULL", name: "index_memory_links_one_upstream"
  end
end
