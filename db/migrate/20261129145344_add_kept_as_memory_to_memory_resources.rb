class AddKeptAsMemoryToMemoryResources < ActiveRecord::Migration[8.2]
  def change
    # The memory a reflection became when its writer kept it as their own, so it is kept once. Emptied if they
    # delete that memory, which offers it again.
    add_reference :memory_resources, :kept_as_memory, foreign_key: { to_table: :memories, on_delete: :nullify }
  end
end
