class AddWelcomeToWorkspaces < ActiveRecord::Migration[8.2]
  def change
    add_column :workspaces, :welcome, :text
  end
end
