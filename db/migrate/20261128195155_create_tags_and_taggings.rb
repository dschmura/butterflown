class CreateTagsAndTaggings < ActiveRecord::Migration[8.2]
  def change
    # A community's words for finding memories: keywords and context, never people. Plain text, so they can be filtered on.
    create_table :tags do |t|
      t.references :workspace, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :normalized_name, null: false
      t.timestamps
    end
    add_index :tags, [ :workspace_id, :normalized_name ], unique: true

    create_table :taggings do |t|
      t.references :tag, null: false, foreign_key: { on_delete: :cascade }
      t.references :taggable, polymorphic: true, null: false
      t.references :added_by, null: false, foreign_key: { to_table: :users, on_delete: :restrict }
      t.timestamps
    end
    add_index :taggings, [ :tag_id, :taggable_type, :taggable_id ], unique: true
    add_check_constraint :taggings, "taggable_type IN ('Memory','MemoryResource')", name: "taggings_taggable_type_valid"
  end
end
