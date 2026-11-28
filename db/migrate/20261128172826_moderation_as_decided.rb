class ModerationAsDecided < ActiveRecord::Migration[8.2]
  def change
    # Two routes, ask the author or ask the admins; nothing is live, so no row says "both".
    remove_check_constraint :removal_requests, "recipients IN ('author','admins','both')", name: "removal_requests_recipients_valid"
    add_check_constraint :removal_requests, "recipients IN ('author','admins')", name: "removal_requests_recipients_valid"
    add_column :removal_requests, :escalated_at, :datetime

    # Flags close with the words removal requests use.
    remove_check_constraint :flags, "outcome IS NULL OR outcome IN ('acted','dismissed')", name: "flags_outcome_valid"
    add_check_constraint :flags, "outcome IS NULL OR outcome IN ('removed','changed','kept')", name: "flags_outcome_valid"

    # "Hide for me": private, instant, undone at will.
    create_table :personal_hides do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :memory_resource, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps
    end
    add_index :personal_hides, [ :user_id, :memory_resource_id ], unique: true

    # A reveal goes through an open item, and keeps whose memory it was for routing after the memory is gone.
    add_reference :author_reveals, :moderation_item, polymorphic: true
    add_reference :author_reveals, :revealed_author, foreign_key: { to_table: :users, on_delete: :restrict }
  end
end
