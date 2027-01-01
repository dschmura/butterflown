require "rails_helper"

RSpec.describe StoredFilesSweepJob do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def waiting_upload(**attributes)
    create(:stored_file, **attributes).seal_upload!(StringIO.new(fixture_bytes("gps.jpg")))
  end

  def claimed_by_a_holder(**attributes)
    stored_file = waiting_upload(holder: create(:user), **attributes)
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

  it "queues a file whose processing started 31 minutes ago and never finished once more, keeping its upload" do
    stored_file = started_and_died(travel_to(40.minutes.ago) { claimed_by_a_holder }, 31.minutes.ago)

    2.times { described_class.perform_now }

    expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision).once
    expect(stored_file.reload).to have_attributes(state: "processing", processing_started_at: nil)
    expect(stored_file.upload).to be_attached
  end

  it "fails such a file as stuck once its second try never finished either, and purges its upload" do
    stored_file = started_and_died(travel_to(80.minutes.ago) { claimed_by_a_holder }, 70.minutes.ago)
    travel_to(35.minutes.ago) { described_class.perform_now }
    started_and_died(stored_file.reload, 31.minutes.ago)

    described_class.perform_now

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "stuck")
    expect(stored_file.upload).not_to be_attached
  end

  it "leaves a file whose processing started 29 minutes ago" do
    stored_file = started_and_died(travel_to(40.minutes.ago) { claimed_by_a_holder }, 29.minutes.ago)

    described_class.perform_now

    expect(stored_file.reload.state).to eq("processing")
  end

  def never_started(**attributes)
    travel_to(StoredFiles.config.sweep_after.ago - 1.minute) { claimed_by_a_holder(**attributes) }
  end

  it "queues a file whose job never started once more, keeping its upload" do
    stored_file = never_started

    described_class.perform_now

    expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision).once
    expect(stored_file.reload.state).to eq("processing")
    expect(stored_file.upload).to be_attached
  end

  it "cleans a file whose job never started, through the job it queues" do
    stored_file = never_started

    perform_enqueued_jobs { described_class.perform_now }

    expect(stored_file.reload.state).to eq("ready")
  end

  it "queues such a file only once while its second job waits" do
    stored_file = never_started

    2.times { described_class.perform_now }

    expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision).once
    expect(stored_file.reload.state).to eq("processing")
  end

  it "fails such a file as stuck once its second job has not started for sweep_after either" do
    stored_file = never_started
    described_class.perform_now

    travel_to(StoredFiles.config.sweep_after.from_now + 1.minute) { described_class.perform_now }

    expect(stored_file.reload).to have_attributes(state: "failed", failure: "stuck")
  end

  it "queues only once a file larger than a size limit the app has since lowered" do
    stored_file = ready_stored_file
    stored_file.original.blob.update_column(:byte_size, StoredFiles.largest_size * 2)
    travel_to(StoredFiles.config.sweep_after.ago - 1.minute) { stored_file.reprocess!(by: stored_file.owner) }
    clear_enqueued_jobs

    2.times { described_class.perform_now }

    expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision).once
  end

  it "queues such a file again at the next sweep when the queue refused the job" do
    stored_file = never_started
    allow(StoredFile::ProcessJob).to receive(:perform_later).and_return(false)
    described_class.perform_now
    allow(StoredFile::ProcessJob).to receive(:perform_later).and_call_original

    described_class.perform_now

    expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision).once
  end

  it "gives a copy of a file it queued again a second job of its own" do
    source = never_started(workspace: create(:workspace))
    described_class.perform_now
    perform_enqueued_jobs
    copy = travel_to(StoredFiles.config.sweep_after.ago - 1.minute) do
      source.reload.copy_for(holder: create(:user), workspace: source.workspace, by: source.uploader)
    end
    clear_enqueued_jobs

    described_class.perform_now

    expect(StoredFile::ProcessJob).to have_been_enqueued.with(copy, copy.revision).once
  end

  it "leaves a file whose job never started, claimed a little less than sweep_after ago" do
    stored_file = travel_to(StoredFiles.config.sweep_after.ago + 1.minute) { claimed_by_a_holder }

    described_class.perform_now

    expect(stored_file.reload.state).to eq("processing")
  end

  it "leaves the raw upload from before of a file that became ready a moment ago" do
    stored_file = hold_raw_upload_from_before(ready_stored_file)

    described_class.perform_now

    expect(stored_file.reload.upload).to be_attached
  end

  it "purges the raw upload from before a ready file still holds and keeps its file and original" do
    stored_file = travel_to(1.hour.ago) { hold_raw_upload_from_before(ready_stored_file) }

    described_class.perform_now

    stored_file.reload
    aggregate_failures do
      expect(stored_file.upload).not_to be_attached
      expect(stored_file.file).to be_attached
      expect(stored_file.original).to be_attached
    end
  end

  # Refuses the file, and dies before its upload is purged.
  def refused_and_died(stored_file)
    allow_any_instance_of(ActiveStorage::Attachment).to receive(:purge).and_raise("the worker died")
    expect { stored_file.fail_stuck!(stored_file.revision) }.to raise_error("the worker died")
    stored_file
  end

  it "purges the upload a refusal left behind when it died before its own purge, keeping the failed row" do
    stored_file = travel_to(1.hour.ago) { refused_and_died(claimed_by_a_holder) }
    blob = stored_file.upload.blob

    perform_enqueued_jobs { described_class.perform_now }

    aggregate_failures do
      expect(stored_file.reload).to have_attributes(state: "failed", failure: "stuck")
      expect(stored_file.upload).not_to be_attached
      expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
      expect(blob.service.exist?(blob.key)).to be(false)
    end
  end

  it "leaves the upload of a file refused a moment ago, whose own purge may still be running" do
    stored_file = refused_and_died(claimed_by_a_holder)

    described_class.perform_now

    expect(stored_file.reload.upload).to be_attached
  end

  it "leaves a refused file's upload that was kept because its key is missing" do
    stored_file = travel_to(1.hour.ago) do
      claimed_by_a_holder.tap do |claimed|
        claimed.update!(original_key_fingerprint: "0123456789abcdef")
        claimed.fail_stuck!(claimed.revision)
      end
    end

    described_class.perform_now

    expect(stored_file.reload.upload).to be_attached
  end

  it "leaves the upload of a refused file that was sealed again after the sweep found it" do
    stored_file = travel_to(1.hour.ago) { refused_and_died(claimed_by_a_holder) }
    found = StoredFile.find(stored_file.id)
    stored_file.seal_upload!(StringIO.new(fixture_bytes("gps.jpg")))

    found.sweep_refused_upload

    expect(stored_file.reload.upload).to be_attached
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
