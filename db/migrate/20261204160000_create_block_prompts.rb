class CreateBlockPrompts < ActiveRecord::Migration[8.2]
  def change
    create_table :block_prompts do |t|
      t.references :workspace, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :blocked, null: false, foreign_key: { to_table: :users, on_delete: :cascade }
      t.timestamps
    end
    add_index :block_prompts, %i[workspace_id user_id blocked_id], unique: true
  end
end
