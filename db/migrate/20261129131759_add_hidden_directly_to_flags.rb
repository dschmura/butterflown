class AddHiddenDirectlyToFlags < ActiveRecord::Migration[8.2]
  def change
    # A flag an admin filed in their own name by hiding something at once. A community's only admin decides their own.
    add_column :flags, :hidden_directly, :boolean, default: false, null: false
  end
end
