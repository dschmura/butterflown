class CreateLongerVideoRequests < ActiveRecord::Migration[8.2]
  # In a transaction, rolling back would delete rows in other tables. See /docs/developer/releasing.
  disable_ddl_transaction!

  def change
    create_table :longer_video_requests do |t|
      t.references :workspace, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :decided_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :stored_file, foreign_key: { on_delete: :nullify }
      t.integer :seconds
      t.bigint :bytes, null: false
      t.text :note
      t.datetime :approved_at
      t.datetime :declined_at
      t.timestamps
      t.index %i[workspace_id user_id], unique: true, where: "approved_at IS NULL AND declined_at IS NULL",
                                        name: "index_longer_video_requests_on_one_waiting"
    end
    add_column :stored_files, :longer_video, :boolean, null: false, default: false
  end
end
