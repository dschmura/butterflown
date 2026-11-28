class KeepRemovalRequests < ActiveRecord::Migration[8.2]
  def change
    # A request outlives its resource, like a flag: who posted it, and whether anonymously, are kept on the request.
    add_reference :removal_requests, :resource_author, foreign_key: { to_table: :users, on_delete: :restrict }
    add_column :removal_requests, :anonymous, :boolean, default: false, null: false
    change_column_null :removal_requests, :memory_resource_id, true
    remove_foreign_key :removal_requests, :memory_resources, on_delete: :cascade
    add_foreign_key :removal_requests, :memory_resources, on_delete: :nullify
  end
end
