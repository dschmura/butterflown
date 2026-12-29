class CreatePhotos < ActiveRecord::Migration[8.2]
  def change
    create_table :photos do |t|
      t.references :owner, null: false, foreign_key: { to_table: :users }
      t.text :description
      t.string :taken_on
      t.string :place
      t.datetime :cleaned_at
      t.string :original_content_type
      t.string :original_key_fingerprint, index: true
      t.timestamps
    end
  end
end
