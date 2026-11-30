class AddInviteeNameAndNoteToInvitations < ActiveRecord::Migration[8.2]
  def change
    change_table :invitations, bulk: true do |t|
      t.text :invitee_name
      t.text :note
    end
  end
end
