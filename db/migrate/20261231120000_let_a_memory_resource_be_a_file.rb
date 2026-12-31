class LetAMemoryResourceBeAFile < ActiveRecord::Migration[8.2]
  # SQLite changes a check by rebuilding the table. Inside a transaction its foreign keys stay on, and dropping the old
  # table would delete every mention and hide that points here.
  disable_ddl_transaction!

  def up
    allow_kinds "kind IN ('written_reflection','photo','file')"
  end

  def down
    if select_value("SELECT 1 FROM memory_resources WHERE kind = 'file' LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "memory_resources holds files; the narrower kind check would refuse them. Remove those rows first."
    end

    allow_kinds "kind IN ('written_reflection','photo')"
  end

  private

  # if_exists: one stopped halfway can be run again.
  def allow_kinds(check)
    remove_check_constraint :memory_resources, name: "memory_resources_kind_valid", if_exists: true
    add_check_constraint :memory_resources, check, name: "memory_resources_kind_valid"
  end
end
