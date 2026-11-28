class AddPhotoDetailsToMemoryResources < ActiveRecord::Migration[8.2]
  def change
    # A photo's own words apart from its caption (alt text), and the date taken and place, encrypted and shown
    # only if whoever added it chooses. photo_cleaned_at marks a stored file stripped of its embedded location.
    change_table :memory_resources, bulk: true do |t|
      t.text :alt_text
      t.string :taken_on
      t.string :place
      t.boolean :share_details, default: false, null: false
      t.datetime :photo_cleaned_at
    end
  end
end
