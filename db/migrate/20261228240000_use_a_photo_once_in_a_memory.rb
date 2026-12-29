class UseAPhotoOnceInAMemory < ActiveRecord::Migration[8.2]
  def change
    add_index :memory_resources, %i[memory_id photo_id], unique: true
  end
end
