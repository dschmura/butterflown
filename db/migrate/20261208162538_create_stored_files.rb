class CreateStoredFiles < ActiveRecord::Migration[8.1]
  def change
    create_table :stored_files do |t|
      t.references :workspace, foreign_key: true
      t.string :holder_type
      t.bigint :holder_id
      t.references :uploader, null: false, foreign_key: { to_table: :users, on_delete: :restrict }
      t.string :kind, null: false
      t.string :state, null: false
      t.string :failure
      t.integer :revision, null: false, default: 0
      t.string :original_content_type
      t.string :original_key_fingerprint
      t.text :details
      t.json :shown_details, null: false, default: []
      t.json :edits, null: false, default: {}
      t.text :description
      t.integer :width
      t.integer :height
      t.timestamps
    end

    add_index :stored_files, [ :holder_type, :holder_id ]
    add_index :stored_files, :state
    add_check_constraint :stored_files, "kind IN ('image', 'pdf')", name: "stored_files_kind_known"
    add_check_constraint :stored_files, "state IN ('waiting', 'processing', 'ready', 'failed')", name: "stored_files_state_known"
    add_check_constraint :stored_files, "(holder_type IS NULL) = (holder_id IS NULL)", name: "stored_files_holder_whole"
    add_index :active_storage_attachments, :blob_id, unique: true, where: "record_type = 'StoredFile'",
      name: "index_active_storage_attachments_on_blob_id_for_stored_files"
  end
end
