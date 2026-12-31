require "rails_helper"
require_relative "../../db/migrate/20261230190000_restart_retention_of_deleted_records"

RSpec.describe RestartRetentionOfDeletedRecords do
  include MigrationRunner

  it "gives what was deleted before the upgrade its full time from now" do
    old = %i[resource project workspace].map { |factory| create(factory).tap { it.update_columns(discarded_at: 1.year.ago) } }
    kept = %i[resource project workspace].map { create(it) }

    freeze_time do
      run_up

      expect(old.map { it.reload.discarded_at }).to all(eq(Time.current))
      expect(kept.map { it.reload.discarded_at }).to all(be_nil)
    end
  end

  it "leaves alone when a member was removed or a client's access ended, since neither is ever purged" do
    records = %i[membership client_access].map { |factory| create(factory).tap { it.update_columns(discarded_at: 1.year.ago) } }

    expect { run_up }.not_to(change { records.map { it.reload.discarded_at } })
  end
end
