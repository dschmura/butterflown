require "rails_helper"

RSpec.describe StoredFile::RehomeJob do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def bare_blob(filename = "chart.jpg") = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("gps.jpg")), filename:, content_type: "image/jpeg")

  def legacy_document_embedding(*blobs, project: create(:project))
    nodes = blobs.map { |blob| ActionText::Attachment.from_attachable(blob).to_html }
    create(:resource, project:).resourceable.tap { |document| document.update!(body: "<p>Quarterly notes</p>#{nodes.join}") }
  end

  def bar_svg(padding: 0) = %(<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"><!--#{"x" * padding}--><rect width="4" height="4"/></svg>)
  def svg_blob(bytes) = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename: "mark.svg", content_type: "image/svg+xml")

  def named_by(node) = GlobalID::Locator.locate_signed(node["sgid"], for: ActionText::Attachable::LOCATOR_NAME)

  def process_rehomed_files = StoredFile.where(state: "processing").find_each { |stored_file| stored_file.process(stored_file.revision) }

  def rehomed_job_args = enqueued_jobs.select { |job| job["job_class"] == described_class.name }.map { |job| job["arguments"] }

  it "turns each bare blob in a document into a stored file the document holds, and rewrites its node once the file is ready" do
    chart = bare_blob("chart.jpg")
    floor_plan = bare_blob("floor-plan.jpg")
    document = legacy_document_embedding(chart, floor_plan)
    described_class.perform_now
    process_rehomed_files

    described_class.perform_now

    stored_files = document.stored_files.order(:id).to_a
    nodes = stored_nodes(document)
    aggregate_failures do
      expect(stored_files.map { |stored_file| stored_file.details["rehomed_from_blob_id"] }).to eq([ chart.id, floor_plan.id ])
      expect(nodes.map { |node| named_by(node) }).to eq(stored_files)
      expect(nodes.map { |node| Document::NODE_ATTRIBUTES_STRIPPED.map { |name| node[name] } }).to all(all(be_nil))
      expect(document.body.to_plain_text).to include("Quarterly notes")
    end
  end

  it "leaves a node on its blob while the file is still processing, saves nothing, and runs again from the start after a wait" do
    chart = bare_blob
    document = travel_to(2.days.ago) { legacy_document_embedding(chart) }
    saved_at = document.reload.updated_at
    freeze_time

    described_class.perform_now

    aggregate_failures do
      expect(document.stored_files.sole.state).to eq("processing")
      expect(stored_nodes(document).map { |node| named_by(node) }).to eq([ chart ])
      expect(document.reload.updated_at).to eq(saved_at)
      expect(described_class).to have_been_enqueued.with(no_args).at(described_class::PASS_WAIT.from_now).exactly(:once)
    end
  end

  it "rewrites a document's ready file and leaves its processing one for the next pass" do
    ready = bare_blob("ready.jpg")
    pending = bare_blob("pending.jpg")
    document = legacy_document_embedding(ready)
    described_class.perform_now
    process_rehomed_files
    document.update!(body: document.body.body.to_html + ActionText::Attachment.from_attachable(pending).to_html)

    described_class.perform_now

    files = document.stored_files.order(:id).to_a
    expect(stored_nodes(document).map { |node| named_by(node) }).to eq([ files.first, pending ])
  end

  it "keeps the blob, its bytes and its node when processing refuses the file, still counts it, and stops there" do
    chart = bare_blob
    document = legacy_document_embedding(chart)
    described_class.perform_now
    stored_file = document.stored_files.sole
    stored_file.update!(state: "failed", failure: "not_allowed")
    clear_enqueued_jobs

    perform_enqueued_jobs { described_class.perform_now }

    aggregate_failures do
      expect(stored_file.reload.state).to eq("failed")
      expect(stored_nodes(document).map { |node| named_by(node) }).to eq([ chart ])
      expect(ActiveStorage::Blob.service.exist?(chart.key)).to be(true)
      expect(StoredFile.legacy_rows_remaining).to eq(1)
      expect(rehomed_job_args).to be_empty
    end
  end

  it "retries the blob's file in place, and passes again after a wait, when it failed as stuck" do
    chart = bare_blob
    document = legacy_document_embedding(chart)
    described_class.perform_now
    failed = document.stored_files.sole
    failed.update!(state: "failed", failure: "stuck")
    clear_enqueued_jobs

    described_class.perform_now

    aggregate_failures do
      expect(document.stored_files.sole).to have_attributes(id: failed.id, state: "processing")
      expect(stored_nodes(document).map { |node| named_by(node) }).to eq([ chart ])
      expect(rehomed_job_args).to eq([ [] ])
    end
  end

  it "draws a bare SVG blob to a PNG and rewrites its node onto the file the document holds" do
    mark = svg_blob(bar_svg)
    document = legacy_document_embedding(mark)

    perform_enqueued_jobs(only: [ described_class, StoredFile::ProcessJob ]) { described_class.perform_now }

    stored_file = document.stored_files.sole
    aggregate_failures do
      expect([ stored_file.state, stored_file.original_content_type, stored_file.file.content_type ]).to eq([ "ready", "image/svg+xml", "image/png" ])
      expect(stored_nodes(document).map { |node| named_by(node) }).to eq([ stored_file ])
    end
  end

  it "keeps the node on a bare SVG blob that processing refuses, so the document still shows the blob's kind-and-size label" do
    mark = svg_blob(bar_svg(padding: StoredFiles.config.svg[:size]))
    document = legacy_document_embedding(mark)

    perform_enqueued_jobs(only: [ described_class, StoredFile::ProcessJob ]) { described_class.perform_now }

    aggregate_failures do
      expect(document.stored_files.sole.state).to eq("failed")
      expect(stored_nodes(document).map { |node| named_by(node) }).to eq([ mark ])
      expect(ActiveStorage::Blob.service.exist?(mark.key)).to be(true)
      expect(StoredFile.legacy_rows_remaining).to eq(1)
    end
  end

  it "is no one's edit: the resource the page shows keeps its time, and no activity is logged" do
    document = travel_to(2.days.ago) { legacy_document_embedding(bare_blob) }
    resource = document.resource
    edited_at = resource.reload.updated_at
    described_class.perform_now
    process_rehomed_files

    described_class.perform_now

    aggregate_failures do
      expect(named_by(stored_nodes(document).sole)).to eq(document.stored_files.sole)
      expect(resource.reload.updated_at).to eq(edited_at)
      expect(ActivityLog.where(created_at: 1.minute.ago..)).to be_empty
    end
  end

  it "is safe to run again: a later run makes no file and leaves each node naming the one it was given" do
    document = legacy_document_embedding(bare_blob)
    described_class.perform_now
    process_rehomed_files
    described_class.perform_now
    rewritten = stored_nodes(document).map { |node| named_by(node) }

    described_class.perform_now

    aggregate_failures do
      expect(StoredFile.count).to eq(1)
      expect(stored_nodes(document).map { |node| named_by(node) }).to eq(rewritten)
    end
  end

  it "resumes after its cursor, the last body it reached" do
    reached = legacy_document_embedding(bare_blob("reached.jpg"))
    after = legacy_document_embedding(bare_blob("after.jpg"))

    described_class.perform_now(reached.body.id)

    expect([ reached.stored_files.count, after.stored_files.count ]).to eq([ 0, 1 ])
  end

  it "enqueues itself again after a full batch, with the last body as the cursor and whether a body is waiting, on the low queue" do
    stub_const("#{described_class}::BATCH_SIZE", 1)
    ActionText::RichText.create!(record: create(:document), name: "summary", body: "Puts body ids out of step with document ids")
    first = legacy_document_embedding(bare_blob("first.jpg"))
    legacy_document_embedding(bare_blob("second.jpg"))

    described_class.perform_now

    aggregate_failures do
      expect(first.body.id).not_to eq(first.id)
      expect(described_class).to have_been_enqueued.on_queue("low").with(first.body.id, true).exactly(:once)
    end
  end

  it "runs again from the start after the last batch when an earlier batch left a body waiting" do
    document = legacy_document_embedding(bare_blob)

    described_class.perform_now(document.body.id, true)

    expect(rehomed_job_args).to eq([ [] ])
  end

  it "does not enqueue itself again after a short batch that left nothing waiting" do
    pasted = bare_blob
    legacy_document_embedding(pasted)
    legacy_document_embedding(pasted)

    described_class.perform_now

    expect(described_class).not_to have_been_enqueued
  end

  it "leaves no document body holding a blob it re-homes once it, its re-enqueues and the processing finish" do
    stub_const("#{described_class}::BATCH_SIZE", 1)
    3.times { |index| legacy_document_embedding(bare_blob("page-#{index}.jpg")) }
    before = StoredFile.legacy_rows_remaining

    perform_enqueued_jobs(only: [ described_class, StoredFile::ProcessJob ]) { described_class.perform_later }

    expect([ before, StoredFile.legacy_rows_remaining ]).to eq([ 3, 0 ])
  end

  it "re-homes and rewrites in one transaction, so a raise after re-homing leaves neither the stored file nor the new node" do
    chart = bare_blob
    document = legacy_document_embedding(chart)
    allow(Rails.error).to receive(:report)
    allow(StoredFile).to receive(:rehome_blob!).and_wrap_original { |rehome, *args, **options| rehome.call(*args, **options) && raise("after re-homing") }

    described_class.perform_now

    aggregate_failures do
      expect(StoredFile.count).to eq(0)
      expect(stored_nodes(document).map { |node| named_by(node) }).to eq([ chart ])
      expect(StoredFile.legacy_rows_remaining).to eq(1)
    end
  end

  it "reports a document that fails and goes on to re-home the next" do
    failing = legacy_document_embedding(bare_blob("failing.jpg"))
    next_one = legacy_document_embedding(bare_blob("next.jpg"))
    allow(Rails.error).to receive(:report)
    allow(StoredFile).to receive(:rehome_blob!).and_wrap_original do |rehome, blob, **options|
      blob.filename.to_s == "failing.jpg" ? raise(ActiveRecord::RecordInvalid) : rehome.call(blob, **options)
    end

    described_class.perform_now

    aggregate_failures do
      expect(Rails.error).to have_received(:report).with(ActiveRecord::RecordInvalid, hash_including(context: { document_id: failing.id }))
      expect(failing.stored_files).to be_empty
      expect(next_one.stored_files.count).to eq(1)
    end
  end

  it "does not run again for a document that fails, so an error that recurs cannot keep it going" do
    legacy_document_embedding(bare_blob)
    allow(Rails.error).to receive(:report)
    allow(StoredFile).to receive(:rehome_blob!).and_raise(ActiveRecord::RecordInvalid)

    described_class.perform_now

    expect(described_class).not_to have_been_enqueued
  end

  it "leaves a blob it may not re-home as it was, still counted, and re-homes the rest of that document" do
    pasted = bare_blob("pasted.jpg")
    own = bare_blob("own.jpg")
    document = legacy_document_embedding(pasted, own)
    legacy_document_embedding(pasted)
    described_class.perform_now
    process_rehomed_files

    described_class.perform_now

    aggregate_failures do
      expect(stored_nodes(document).map { |node| named_by(node) }).to eq([ pasted, document.stored_files.sole ])
      expect(document.stored_files.sole.details["rehomed_from_blob_id"]).to eq(own.id)
      expect(StoredFile.legacy_rows_remaining).to eq(2)
    end
  end
end
