class AddJoiningToMemberships < ActiveRecord::Migration[8.2]
  def change
    change_table :memberships, bulk: true do |t|
      # The step a new member is on; nil once they have finished joining, and for every member before this.
      t.string :joining_step
      t.integer :arrived_year
      t.boolean :arrived_year_approximate, default: false, null: false
      t.integer :left_year
      t.boolean :left_year_approximate, default: false, null: false
    end
    add_check_constraint :memberships, "joining_step IN ('welcome','guidelines','mentions','profile')",
      name: "memberships_joining_step_valid"
  end
end
