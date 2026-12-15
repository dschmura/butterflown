class WidenStoredFileKinds < ActiveRecord::Migration[8.2]
  def up
    remove_check_constraint :stored_files, name: "stored_files_kind_known"
    add_check_constraint :stored_files, "kind IN ('image', 'pdf', 'audio', 'video', 'caption')", name: "stored_files_kind_known"
  end

  def down
    if select_value("SELECT 1 FROM stored_files WHERE kind IN ('audio', 'video', 'caption') LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "stored_files holds audio or video rows (or captions); the narrower kind check would refuse them. Remove those rows first."
    end

    remove_check_constraint :stored_files, name: "stored_files_kind_known"
    add_check_constraint :stored_files, "kind IN ('image', 'pdf')", name: "stored_files_kind_known"
  end
end
