class CreateOperatorInterventions < ActiveRecord::Migration[8.2]
  def change
    # An operator stepping in short of suspending a community: appointing a member, then removing an abusing admin.
    create_table :operator_interventions do |t|
      t.references :workspace, null: false, foreign_key: { on_delete: :cascade }
      t.references :operator, null: false, foreign_key: { to_table: :users, on_delete: :restrict }
      t.references :appointed, null: false, foreign_key: { to_table: :users, on_delete: :restrict }
      t.references :removed, null: false, foreign_key: { to_table: :users, on_delete: :restrict }
      t.string :appointed_as, null: false
      t.string :removal, null: false
      t.text :reason, null: false
      t.timestamps
    end
    add_check_constraint :operator_interventions, "appointed_as IN ('admin','owner')", name: "operator_interventions_appointed_as_valid"
    add_check_constraint :operator_interventions, "removal IN ('removed','removed_for_cause')", name: "operator_interventions_removal_valid"
  end
end
