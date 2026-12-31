# Deleted records were kept forever until PurgeDeletedRecordsJob, so those already deleted get their full time from this upgrade.
class RestartRetentionOfDeletedRecords < ActiveRecord::Migration[8.2]
  def up
    now = connection.quote(Time.current)
    %w[resources projects workspaces].each do |table|
      execute "UPDATE #{table} SET discarded_at = #{now} WHERE discarded_at IS NOT NULL"
    end
  end

  def down; end
end
