# Sign-up agreements live on users.code_of_conduct_accepted_at since CarrySignUpAgreementsToUsers. Copies any the
# backfill missed, drops the old rows, and from then on every agreement names its community. Safe to run twice.
class DropSignUpAgreementRows < ActiveRecord::Migration[8.2]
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
    execute <<~SQL.squish
      DELETE FROM code_of_conduct_acceptances
      WHERE workspace_id IS NULL
        AND user_id IN (SELECT id FROM users WHERE code_of_conduct_accepted_at IS NOT NULL)
    SQL
    change_column_null :code_of_conduct_acceptances, :workspace_id, false
  end

  def down
    change_column_null :code_of_conduct_acceptances, :workspace_id, true
  end
end
