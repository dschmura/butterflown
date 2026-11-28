class HardenModeration < ActiveRecord::Migration[8.2]
  def change
    # Which open item hid a resource, so it comes back only when none still does.
    add_column :removal_requests, :hid_at, :datetime
    add_column :flags, :hid_at, :datetime

    # A flag outlives what it was about: who posted it, and whether anonymously, are kept on the flag.
    add_reference :flags, :flagged_author, foreign_key: { to_table: :users, on_delete: :restrict }
    add_column :flags, :anonymous, :boolean, default: false, null: false
    change_column_null :flags, :flaggable_type, true
    change_column_null :flags, :flaggable_id, true

    # A reveal outlives the memory it revealed.
    change_column_null :author_reveals, :memory_id, true
    remove_foreign_key :author_reveals, :memories, on_delete: :cascade
    add_foreign_key :author_reveals, :memories, on_delete: :nullify
  end
end
