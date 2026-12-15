# A workspace's own lower file limits and kinds turned off; {} means the app's limits apply. See /docs/developer/stored-files.
class AddFileLimitsToWorkspaces < ActiveRecord::Migration[8.2]
  def change
    add_column :workspaces, :file_limits, :json, default: {}, null: false
  end
end
