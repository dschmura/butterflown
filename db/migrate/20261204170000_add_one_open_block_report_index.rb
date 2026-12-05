class AddOneOpenBlockReportIndex < ActiveRecord::Migration[8.2]
  def change
    add_index :block_reports, %i[workspace_id reporter_id reported_id], unique: true, where: "resolved_at IS NULL",
      name: "index_block_reports_one_open_per_person"
  end
end
