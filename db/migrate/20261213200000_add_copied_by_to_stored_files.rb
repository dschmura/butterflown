class AddCopiedByToStoredFiles < ActiveRecord::Migration[8.2]
  def change
    add_reference :stored_files, :copied_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: true
  end
end
