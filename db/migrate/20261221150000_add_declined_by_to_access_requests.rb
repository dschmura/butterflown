class AddDeclinedByToAccessRequests < ActiveRecord::Migration[8.2]
  def change
    add_reference :access_requests, :declined_by, foreign_key: { to_table: :users, on_delete: :nullify }
  end
end
