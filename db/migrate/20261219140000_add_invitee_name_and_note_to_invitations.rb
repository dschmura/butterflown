class AddInviteeNameAndNoteToInvitations < ActiveRecord::Migration[8.2]
  # if_not_exists: some forks built these columns before the template had them.
  def change
    add_column :invitations, :invitee_name, :text, if_not_exists: true
    add_column :invitations, :note, :text, if_not_exists: true
  end
end
