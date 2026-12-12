require "rails_helper"

RSpec.describe StoredFilesSweepJob do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def waiting_upload(**attributes)
    stored_file = create(:stored_file, **attributes)
    stored_file.upload.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg")
    stored_file
  end

  def claimed_by_a_holder
    stored_file = waiting_upload(holder: create(:user))
    stored_file.begin_processing!
    stored_file
  end

  def started_and_died(stored_file, started_at)
    allow(StoredFile::Cleaning).to receive(:clean_image).and_raise("the worker died")
    travel_to(started_at) { expect { stored_file.process(stored_file.revision) }.to raise_error("the worker died") }
    stored_file
  end

  it "destroys an unclaimed waiting file older than the grace period and purges its upload" do
    stored_file = travel_to(3.days.ago) { waiting_upload }
    blob = stored_file.upload.blob

    perform_enqueued_jobs { described_class.perform_now }

    aggregate_failures do
      expect(StoredFile.exists?(stored_file.id)).to be(false)
      expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
    end
  end

  it "keeps a waiting file younger than the grace period" do
    stored_file = travel_to(1.day.ago) { waiting_upload }

    perform_enqueued_jobs { described_class.perform_now }

    expect(StoredFile.exists?(stored_file.id)).to be(true)
  end

  it "leaves an old waiting file that has a holder" do
    holder = create(:user)
    stored_file = travel_to(3.days.ago) { waiting_upload(holder:) }

    perform_enqueued_jobs { described_class.perform_now }

    expect(StoredFile.exists?(stored_file.id)).to be(true)
  end

  it "leaves a claimed file whose job has not started, 31 minutes after the claim" do
    stored_file = travel_to(31.minutes.ago) { claimed_by_a_holder }

    described_class.perform_now

    expect(stored_file.reload).to have_attributes(state: "processing", processing_started_at: nil)
    expect(stored_file.upload).to be_attached
  end

  it "fails as stuck a file whose processing started 31 minutes ago and never finished, and purges its upload" do
    stored_file = started_and_died(travel_to(40.minutes.ago) { claimed_by_a_holder }, 31.minutes.ago)

    described_class.perform_now

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "stuck")
    expect(stored_file.upload).not_to be_attached
  end

  it "leaves a file whose processing started 29 minutes ago" do
    stored_file = started_and_died(travel_to(40.minutes.ago) { claimed_by_a_holder }, 29.minutes.ago)

    described_class.perform_now

    expect(stored_file.reload.state).to eq("processing")
  end

  it "fails as stuck a file whose job never started, once it was claimed more than sweep_after ago" do
    stored_file = travel_to(StoredFiles.config.sweep_after.ago - 1.minute) { claimed_by_a_holder }

    described_class.perform_now

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "stuck")
  end

  it "leaves a file whose job never started, claimed a little less than sweep_after ago" do
    stored_file = travel_to(StoredFiles.config.sweep_after.ago + 1.minute) { claimed_by_a_holder }

    described_class.perform_now

    expect(stored_file.reload.state).to eq("processing")
  end

  it "leaves the raw upload of a file that became ready a moment ago" do
    stored_file = ready_stored_file
    stored_file.upload.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg")

    described_class.perform_now

    expect(stored_file.reload.upload).to be_attached
  end

  it "purges the raw upload a ready file still holds and keeps its file and original" do
    stored_file = travel_to(1.hour.ago) do
      ready_stored_file.tap { |ready| ready.upload.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg") }
    end

    described_class.perform_now

    stored_file.reload
    aggregate_failures do
      expect(stored_file.upload).not_to be_attached
      expect(stored_file.file).to be_attached
      expect(stored_file.original).to be_attached
    end
  end

  it "carries on past a row that fails and reports it" do
    failing, swept = travel_to(3.days.ago) { [ waiting_upload, waiting_upload ] }
    allow(Rails.error).to receive(:report)
    allow_any_instance_of(StoredFile).to receive(:sweep_unclaimed).and_wrap_original do |original, *arguments|
      raise "storage is down" if original.receiver.id == failing.id

      original.call(*arguments)
    end

    described_class.perform_now

    aggregate_failures do
      expect(StoredFile.exists?(swept.id)).to be(false)
      expect(StoredFile.exists?(failing.id)).to be(true)
      expect(Rails.error).to have_received(:report).with(an_instance_of(RuntimeError), handled: true, context: { stored_file_id: failing.id, job: described_class.name })
    end
  end
end
