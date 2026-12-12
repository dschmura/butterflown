class AddCopiedFromToStoredFiles < ActiveRecord::Migration[8.2]
  def change
    add_reference :stored_files, :copied_from, foreign_key: { to_table: :stored_files, on_delete: :nullify }, index: true
  end
end
