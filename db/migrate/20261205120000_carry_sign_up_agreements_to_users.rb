# A sign-up agreement used to be a code_of_conduct_acceptances row with no community; it now lives on the user.
# Copies the earliest one across where the user has none, so nobody who agreed is asked again. Safe to run twice.
class CarrySignUpAgreementsToUsers < ActiveRecord::Migration[8.2]
  def up
    execute <<~SQL.squish
      UPDATE users
      SET code_of_conduct_accepted_at = (
        SELECT MIN(created_at) FROM code_of_conduct_acceptances
        WHERE code_of_conduct_acceptances.user_id = users.id AND code_of_conduct_acceptances.workspace_id IS NULL
      )
      WHERE code_of_conduct_accepted_at IS NULL
        AND EXISTS (
          SELECT 1 FROM code_of_conduct_acceptances
          WHERE code_of_conduct_acceptances.user_id = users.id AND code_of_conduct_acceptances.workspace_id IS NULL
        )
    SQL
  end

  def down
  end
end
