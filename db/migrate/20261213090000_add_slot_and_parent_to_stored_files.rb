class AddSlotAndParentToStoredFiles < ActiveRecord::Migration[8.2]
  def change
    add_column :stored_files, :slot, :string
    add_column :stored_files, :position, :integer
    add_column :stored_files, :label, :string
    add_reference :stored_files, :parent, foreign_key: { to_table: :stored_files }, index: true
    # The slot index answers every holder-only query too.
    remove_index :stored_files, [ :holder_type, :holder_id ], name: "index_stored_files_on_holder_type_and_holder_id"
    add_index :stored_files, [ :holder_type, :holder_id, :slot ]
  end
end
