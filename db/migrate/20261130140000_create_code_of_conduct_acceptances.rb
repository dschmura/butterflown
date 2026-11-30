class CreateCodeOfConductAcceptances < ActiveRecord::Migration[8.2]
  def change
    create_table :code_of_conduct_acceptances do |t|
      t.references :user, null: false, foreign_key: true, index: false
      # Nil when the acceptance was made at sign-up, before any community.
      t.references :workspace, foreign_key: true
      t.string :version, null: false
      t.datetime :created_at, null: false
    end
    add_index :code_of_conduct_acceptances, %i[user_id workspace_id version], name: "index_code_of_conduct_acceptances_on_who_where_which"
  end
end
