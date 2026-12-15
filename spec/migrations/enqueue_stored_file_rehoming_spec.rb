require "rails_helper"
require_relative "../../db/migrate/20261210210000_enqueue_stored_file_rehoming"

RSpec.describe EnqueueStoredFileRehoming do
  include ActiveJob::TestHelper

  it "enqueues the re-homing job once, from the first body, where a document has a body" do
    create(:resource)
    migration = described_class.new

    ActiveRecord::Migration.suppress_messages { migration.migrate(:up) }

    expect(StoredFile::RehomeJob).to have_been_enqueued.with(no_args).exactly(:once)
  end

  it "schedules the job ten minutes out, so the container being replaced is gone before it is due" do
    create(:resource)
    migration = described_class.new

    freeze_time do
      ActiveRecord::Migration.suppress_messages { migration.migrate(:up) }

      expect(StoredFile::RehomeJob).to have_been_enqueued.at(10.minutes.from_now)
    end
  end

  it "enqueues nothing on a database with no document bodies, where a fresh one has no job queue yet either" do
    ActionText::RichText.create!(record: create(:project), name: "body", body: "Not a document's")
    migration = described_class.new

    ActiveRecord::Migration.suppress_messages { migration.migrate(:up) }

    expect(enqueued_jobs.map { |job| job["job_class"] }).not_to include("StoredFile::RehomeJob")
  end

  it "runs on a database whose job is gone, enqueuing nothing" do
    create(:resource)
    hide_const("StoredFile::RehomeJob")
    migration = described_class.new

    ActiveRecord::Migration.suppress_messages { migration.migrate(:up) }

    expect(enqueued_jobs.map { |job| job["job_class"] }).not_to include("StoredFile::RehomeJob")
  end

  it "reverses without doing anything" do
    create(:resource)
    migration = described_class.new

    ActiveRecord::Migration.suppress_messages { migration.migrate(:down) }

    expect(enqueued_jobs.map { |job| job["job_class"] }).not_to include("StoredFile::RehomeJob")
  end
end
