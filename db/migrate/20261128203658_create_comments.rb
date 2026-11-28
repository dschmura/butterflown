class CreateComments < ActiveRecord::Migration[8.2]
  def change
    # A lightweight acknowledgement under a memory or under someone's reflection on it. memory_id is kept
    # for both, so a comment hides and goes with its memory.
    create_table :comments do |t|
      t.references :memory, null: false, foreign_key: { on_delete: :cascade }
      t.references :commentable, polymorphic: true, null: false
      t.references :author, null: false, foreign_key: { to_table: :users, on_delete: :restrict }
      t.text :body, null: false
      t.datetime :hidden_at
      t.timestamps
    end
    add_check_constraint :comments, "commentable_type IN ('Memory','MemoryResource')", name: "comments_commentable_type_valid"

    # Comments can be flagged now, as the spec has it.
    remove_check_constraint :flags, "flaggable_type IN ('Memory','MemoryResource')", name: "flags_flaggable_type_valid"
    add_check_constraint :flags, "flaggable_type IN ('Memory','MemoryResource','Comment')", name: "flags_flaggable_type_valid"
  end
end
