class WidenStoredFileKinds < ActiveRecord::Migration[8.2]
  def up
    remove_check_constraint :stored_files, name: "stored_files_kind_known"
    add_check_constraint :stored_files, "kind IN ('image', 'pdf', 'audio', 'video', 'caption')", name: "stored_files_kind_known"
  end

  def down
    remove_check_constraint :stored_files, name: "stored_files_kind_known"
    add_check_constraint :stored_files, "kind IN ('image', 'pdf')", name: "stored_files_kind_known"
  end
end
