class CreateEmbeds < ActiveRecord::Migration[8.2]
  def change
    create_table :embeds do |t|
      t.references :workspace, null: false, foreign_key: true
      t.references :creator, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :holder, polymorphic: true
      t.string :provider, null: false
      t.string :media_key, null: false
      t.string :state, null: false, default: "waiting"
      t.text :title
      t.datetime :checked_at
      t.timestamps
    end
  end
end
