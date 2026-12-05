class AddInvitationMessageToWorkspaces < ActiveRecord::Migration[8.2]
  def change
    add_column :workspaces, :invitation_message, :text
  end
end
