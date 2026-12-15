require "rails_helper"

RSpec.describe StoredFile::RehomeOriginalsJob do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def attach_legacy_original(attached, crop: { "x" => 10, "y" => 20, "w" => 300, "h" => 300 })
    attached.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "original.jpg", content_type: "image/jpeg", metadata: { "crop" => crop })
    attached.blob
  end

  def clean_rehomed_originals = StoredFile.where(state: "processing").find_each { |stored_file| stored_file.process(stored_file.revision) }

  def cropper_address(model) = model.identity.cropper_url { |attachment| "attachment #{attachment.blob_id}" }

  it "re-homes a user's old avatar original onto a stored file they hold and uploaded, and keeps the attachment while it is processing" do
    user = create(:user)
    blob = attach_legacy_original(user.avatar_original)

    described_class.perform_now

    stored_file = user.stored_files.sole
    aggregate_failures do
      expect([ stored_file.holder, stored_file.uploader, stored_file.workspace, stored_file.kind, stored_file.state ]).to eq([ user, user, nil, "image", "processing" ])
      expect(stored_file.edits).to eq("crop" => { "x" => 10, "y" => 20, "w" => 300, "h" => 300 })
      expect(stored_file.details["rehomed_from_blob_id"]).to eq(blob.id)
      expect(stored_file).to be_upload_sealed
      expect(stored_file.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
      expect(user.reload.avatar_original.blob).to eq(blob)
      expect(cropper_address(user)).to eq("attachment #{blob.id}")
      expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision)
    end
  end

  it "leaves the old avatar and logo originals as the only files in storage holding their bytes" do
    with_own_storage do |root|
      user = create(:user)
      blobs = [ attach_legacy_original(user.avatar_original), attach_legacy_original(user.workspaces.sole.logo_original) ]

      described_class.perform_now

      expect(files_under(root).size).to eq(4)
      expect(files_holding(fixture_bytes("gps.jpg"), root)).to match_array(blobs.map { it.service.path_for(it.key) })
    end
  end

  it "retries in place a logo original whose upload's key was lost, sealing the old bytes under the newest key" do
    workspace = create(:user).workspaces.sole
    attach_legacy_original(workspace.logo_original)
    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ "a" * 32 ])
    described_class.perform_now
    allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ "b" * 32 ])
    clean_rehomed_originals
    failed = workspace.stored_files.sole
    expect(failed).to have_attributes(state: "failed", failure: "source_unreadable", owner: nil)

    described_class.perform_now
    clean_rehomed_originals

    expect(failed.reload.state).to eq("ready")
    expect(failed.opened_original.read).to eq(fixture_bytes("gps.jpg"))
  end

  it "purges the old avatar original once its stored file is ready, and the cropper then loads the cleaned copy from the files route" do
    user = create(:user)
    blob = attach_legacy_original(user.avatar_original)
    described_class.perform_now
    clean_rehomed_originals

    described_class.perform_now

    stored_file = user.stored_files.sole
    aggregate_failures do
      expect(stored_file.state).to eq("ready")
      expect(user.reload.avatar_original).not_to be_attached
      expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
      expect(cropper_address(user)).to eq(Rails.application.routes.url_helpers.stored_file_path(stored_file.signed_id(purpose: :stored_file)))
    end
  end

  it "re-homes a workspace's old logo original with no uploader, so its original is served to nobody, the workspace's owner included" do
    owner = create(:user)
    workspace = owner.workspaces.sole
    attach_legacy_original(workspace.logo_original)
    described_class.perform_now
    clean_rehomed_originals

    described_class.perform_now

    stored_file = workspace.stored_files.sole
    aggregate_failures do
      expect([ stored_file.holder, stored_file.uploader, stored_file.workspace, stored_file.state ]).to eq([ workspace, nil, workspace, "ready" ])
      expect(stored_file.original_for?(owner)).to be(false)
      expect(stored_file.visible_to?(owner)).to be(true)
      expect(workspace.reload.logo_original).not_to be_attached
    end
  end

  it "keeps the old original and its bytes for good when processing refuses its stored file, reports it, and does not pass again" do
    user = create(:user)
    blob = attach_legacy_original(user.avatar_original)
    described_class.perform_now
    stored_file = user.stored_files.sole
    stored_file.update!(state: "failed", failure: "not_allowed")
    clear_enqueued_jobs
    allow(Rails.error).to receive(:report)

    described_class.perform_now

    aggregate_failures do
      expect(user.reload.avatar_original.blob).to eq(blob)
      expect(ActiveStorage::Blob.service.exist?(blob.key)).to be(true)
      expect(Rails.error).to have_received(:report).with(described_class::NotRehomed, hash_including(context: { attachment_id: user.avatar_original.id }))
      expect(described_class).not_to have_been_enqueued
    end
  end

  it "retries in place a stored original it made that failed as cleaner_unavailable, keeping the old original meanwhile" do
    user = create(:user)
    blob = attach_legacy_original(user.avatar_original)
    described_class.perform_now
    failed = user.stored_files.sole
    failed.update!(state: "failed", failure: "cleaner_unavailable")
    failed.upload.purge
    clear_enqueued_jobs

    described_class.perform_now

    retried = user.stored_files.sole
    aggregate_failures do
      expect([ retried.id, retried.state, retried.revision ]).to eq([ failed.id, "processing", failed.revision + 1 ])
      expect(retried.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
      expect(user.reload.avatar_original.blob).to eq(blob)
      expect(StoredFile::ProcessJob).to have_been_enqueued.with(retried, retried.revision)
    end
  end

  it "leaves a stored original it made failed for good, and reports it, once three retries have failed too" do
    user = create(:user)
    attach_legacy_original(user.avatar_original)
    described_class.perform_now
    3.times do
      user.stored_files.sole.update!(state: "failed", failure: "stuck")
      described_class.perform_now
    end
    user.stored_files.sole.update!(state: "failed", failure: "stuck")
    clear_enqueued_jobs
    allow(Rails.error).to receive(:report)

    described_class.perform_now

    aggregate_failures do
      expect(user.stored_files.sole.state).to eq("failed")
      expect(Rails.error).to have_received(:report).with(described_class::NotRehomed, hash_including(context: { attachment_id: user.avatar_original.id }))
      expect(StoredFile::ProcessJob).not_to have_been_enqueued
    end
  end

  it "keeps a user's own newer upload that failed as cleaner_unavailable, and the old original with it, reporting it" do
    user = create(:user)
    upload = create(:stored_file, holder: user, uploader: user, state: "failed", failure: "cleaner_unavailable")
    blob = attach_legacy_original(user.avatar_original)
    allow(Rails.error).to receive(:report)

    described_class.perform_now

    aggregate_failures do
      expect(user.stored_files.to_a).to eq([ upload ])
      expect([ upload.reload.state, upload.revision ]).to eq([ "failed", 0 ])
      expect(user.reload.avatar_original.blob).to eq(blob)
      expect(Rails.error).to have_received(:report).with(described_class::NotRehomed, hash_including(context: { attachment_id: user.avatar_original.id }))
    end
  end

  it "leaves an old original whose bytes are a PDF, though named an image, and reports it" do
    owner = create(:user)
    workspace = owner.workspaces.sole
    workspace.logo_original.attach(io: StringIO.new(fixture_bytes("sample.pdf")), filename: "logo.png", content_type: "image/png", identify: false)
    allow(Rails.error).to receive(:report)

    described_class.perform_now

    aggregate_failures do
      expect(workspace.stored_files).to be_empty
      expect(workspace.reload.logo_original).to be_attached
      expect(Rails.error).to have_received(:report).with(described_class::NotRehomed, hash_including(context: { attachment_id: workspace.logo_original.id }))
    end
  end

  it "purges the old original of a user whose newer stored original is ready, making no second one and reporting nothing" do
    user = create(:user)
    held = ready_stored_file(holder: user, uploader: user)
    blob = attach_legacy_original(user.avatar_original)
    allow(Rails.error).to receive(:report)

    described_class.perform_now

    aggregate_failures do
      expect(user.stored_files.to_a).to eq([ held ])
      expect(user.reload.avatar_original).not_to be_attached
      expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
      expect(Rails.error).not_to have_received(:report)
    end
  end

  it "judges by the newest stored original, the one the cropper takes, so an older ready one does not purge the attachment" do
    user = create(:user)
    ready_stored_file(holder: user, uploader: user)
    create(:stored_file, holder: user, uploader: user, state: "processing")
    blob = attach_legacy_original(user.avatar_original)

    described_class.perform_now

    expect(user.reload.avatar_original.blob).to eq(blob)
  end

  it "keeps the old original of a workspace whose newer stored original is still processing, and passes again after a wait" do
    owner = create(:user)
    workspace = owner.workspaces.sole
    held = create(:stored_file, holder: workspace, uploader: owner, workspace:, state: "processing")
    blob = attach_legacy_original(workspace.logo_original)
    freeze_time

    described_class.perform_now

    aggregate_failures do
      expect(workspace.stored_files.to_a).to eq([ held ])
      expect(workspace.reload.logo_original.blob).to eq(blob)
      expect(described_class).to have_been_enqueued.with(no_args).at(described_class::PASS_WAIT.from_now).exactly(:once)
    end
  end

  it "reports an original whose bytes are gone and goes on to re-home the next" do
    lost = create(:user)
    lost_blob = attach_legacy_original(lost.avatar_original)
    ActiveStorage::Blob.service.delete(lost_blob.key)
    next_one = create(:user)
    attach_legacy_original(next_one.avatar_original)
    allow(Rails.error).to receive(:report)

    described_class.perform_now

    aggregate_failures do
      expect(Rails.error).to have_received(:report).with(ActiveStorage::FileNotFoundError, hash_including(context: { attachment_id: lost.avatar_original.id }))
      expect(lost.stored_files).to be_empty
      expect(next_one.stored_files.count).to eq(1)
    end
  end

  it "runs again from the start after a wait while a file is still processing" do
    attach_legacy_original(create(:user).avatar_original)
    freeze_time

    described_class.perform_now

    expect(described_class).to have_been_enqueued.with(no_args).at(described_class::PASS_WAIT.from_now).exactly(:once)
  end

  it "is safe to run again: a later run makes no second file and purges nothing more" do
    user = create(:user)
    attach_legacy_original(user.avatar_original)
    described_class.perform_now
    described_class.perform_now
    clean_rehomed_originals
    described_class.perform_now
    rehomed = user.stored_files.sole

    described_class.perform_now

    aggregate_failures do
      expect(user.stored_files.to_a).to eq([ rehomed ])
      expect(rehomed.reload.state).to eq("ready")
    end
  end

  it "resumes after its cursor, the last original it reached" do
    reached = create(:user)
    attach_legacy_original(reached.avatar_original)
    after = create(:user)
    attach_legacy_original(after.avatar_original)

    described_class.perform_now(reached.avatar_original.id)

    expect([ reached.stored_files.count, after.stored_files.count ]).to eq([ 0, 1 ])
  end

  it "enqueues itself again after a full batch, with the last original as the cursor and whether one is waiting, on the low queue" do
    stub_const("#{described_class}::BATCH_SIZE", 1)
    first = create(:user)
    attach_legacy_original(first.avatar_original)
    attach_legacy_original(create(:user).avatar_original)

    described_class.perform_now

    expect(described_class).to have_been_enqueued.on_queue("low").with(first.avatar_original.id, true).exactly(:once)
  end

  it "leaves no avatar or logo original from before stored files once it, its re-enqueues and the cleaning finish" do
    stub_const("#{described_class}::BATCH_SIZE", 1)
    2.times { attach_legacy_original(create(:user).avatar_original) }
    attach_legacy_original(create(:user).workspaces.sole.logo_original)
    before = described_class.legacy_originals_remaining

    perform_enqueued_jobs(only: [ described_class, StoredFile::ProcessJob ]) { described_class.perform_later }

    expect([ before, described_class.legacy_originals_remaining, StoredFile.where(state: "ready").count ]).to eq([ 3, 0, 3 ])
  end

  it "has nothing to do where no avatar or logo original is left from before stored files" do
    user = create(:user)
    user.avatar.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "avatar.jpg", content_type: "image/jpeg")

    described_class.perform_now

    aggregate_failures do
      expect(StoredFile.count).to eq(0)
      expect(described_class).not_to have_been_enqueued
    end
  end
end
