require "rails_helper"
require_relative "../../db/migrate/20261210230000_enqueue_stored_original_rehoming"

RSpec.describe EnqueueStoredOriginalRehoming do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def attach_photo(attached) = attached.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "photo.jpg", content_type: "image/jpeg")

  include MigrationRunner

  def enqueued_rehomes = enqueued_jobs.map { |job| job["job_class"] }.grep("StoredFile::RehomeOriginalsJob")

  it "enqueues the original re-homing job once where a user's avatar original exists" do
    attach_photo(create(:user).avatar_original)

    run_up

    expect(StoredFile::RehomeOriginalsJob).to have_been_enqueued.with(no_args).exactly(:once)
  end

  it "schedules it ten minutes out, so the container being replaced is gone before it is due" do
    attach_photo(create(:user).avatar_original)

    freeze_time do
      run_up

      expect(StoredFile::RehomeOriginalsJob).to have_been_enqueued.at(10.minutes.from_now)
    end
  end

  it "enqueues it once where only a workspace's logo original exists" do
    attach_photo(create(:workspace).logo_original)

    run_up

    expect(StoredFile::RehomeOriginalsJob).to have_been_enqueued.with(no_args).exactly(:once)
  end

  it "enqueues nothing where an avatar has only its cropped picture, which is not an original" do
    attach_photo(create(:user).avatar)

    run_up

    expect(enqueued_rehomes).to be_empty
  end

  it "enqueues nothing on a database with no attachments" do
    create(:user)

    run_up

    expect(enqueued_rehomes).to be_empty
  end

  it "runs on a database whose job is gone, enqueuing nothing" do
    attach_photo(create(:user).avatar_original)
    hide_const("StoredFile::RehomeOriginalsJob")

    run_up

    expect(enqueued_rehomes).to be_empty
  end

  it "reverses without doing anything" do
    attach_photo(create(:user).avatar_original)

    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(:down) }

    expect(enqueued_rehomes).to be_empty
  end
end
