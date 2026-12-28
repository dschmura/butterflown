class AddPositionToMemoryResources < ActiveRecord::Migration[8.2]
  def change
    add_column :memory_resources, :position, :integer
  end
end
