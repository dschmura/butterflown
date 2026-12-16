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

  it "makes a file again from the blob once the one processing refused is released" do
    document = legacy_document_embedding(bare_blob)
    described_class.perform_now
    refused = document.stored_files.sole
    refused.update!(state: "failed", failure: "not_allowed")

    perform_enqueued_jobs { refused.release! }
    described_class.perform_now
    process_rehomed_files
    described_class.perform_now

    made_again = document.stored_files.reload.sole
    expect(made_again).to have_attributes(state: "ready", id: be > refused.id)
    expect(stored_nodes(document).map { |node| named_by(node) }).to eq([ made_again ])
  end

  it "makes the file on a later run when storage refused its bytes as the text's transaction committed" do
    document = legacy_document_embedding(bare_blob)
    refuse_sealed_bytes
    described_class.perform_now
    expect(document.stored_files.reload).to be_empty

    accept_sealed_bytes
    described_class.perform_now

    expect(document.stored_files.reload.sole).to have_attributes(state: "processing", upload: be_attached)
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

  it "keeps the node on a bare SVG blob over the SVG size, re-homing nothing, so the document still shows the blob's kind-and-size label" do
    mark = svg_blob(bar_svg(padding: StoredFiles.config.svg[:size]))
    document = legacy_document_embedding(mark)

    perform_enqueued_jobs(only: [ described_class, StoredFile::ProcessJob ]) { described_class.perform_now }

    aggregate_failures do
      expect(document.stored_files).to be_empty
      expect(stored_nodes(document).map { |node| named_by(node) }).to eq([ mark ])
      expect(ActiveStorage::Blob.service.exist?(mark.key)).to be(true)
      expect(StoredFile.legacy_rows_remaining).to eq(1)
    end
  end

  it "is no one's edit: the resource the page shows keeps its time, and no activity is logged" do
    document = travel_to(2.days.ago) { legacy_document_embedding(bare_blob) }
    resource = document.resource
    edited_at = [ resource, document ].map { it.reload.updated_at }
    described_class.perform_now
    process_rehomed_files

    described_class.perform_now

    aggregate_failures do
      expect(named_by(stored_nodes(document).sole)).to eq(document.stored_files.sole)
      expect([ resource, document ].map { it.reload.updated_at }).to eq(edited_at)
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
      expect(Rails.error).to have_received(:report).with(having_attributes(message: "ActiveRecord::RecordInvalid"), context: { record_type: "Document", record_id: failing.id })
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

  it "refreshes the document's open page once its node names the finished file" do
    document = legacy_document_embedding(bare_blob)
    described_class.perform_now
    process_rehomed_files

    expect { described_class.perform_now }.to have_broadcasted_to(document.to_gid_param).exactly(:once)
  end

  it "waits for the rest of a document's files even when its page can't be refreshed" do
    document = legacy_document_embedding(bare_blob("ready.jpg"), bare_blob("pending.jpg"))
    described_class.perform_now
    document.stored_files.order(:id).first.then { it.process(it.revision) }
    clear_enqueued_jobs
    allow(Turbo::StreamsChannel).to receive(:broadcast_refresh_to).and_raise("no cable")

    described_class.perform_now

    expect(rehomed_job_args).to eq([ [] ])
  end

  it "keeps a person's text, and every file it names, when they save between two passes" do
    chart = bare_blob
    document = legacy_document_embedding(chart)
    described_class.perform_now
    process_rehomed_files
    rehomed = document.stored_files.sole
    writer = document.resource.created_by
    workspace = document.resource.project.workspace
    added = create(:stored_file, uploader: writer, workspace:)
    added.seal_upload!(StringIO.new(fixture_bytes("gps.jpg")))
    nodes = [ chart, added ].map { ActionText::Attachment.from_attachable(it).to_html }
    Document.find(document.id).write("<p>Rewritten notes</p>#{nodes.join}", by: writer, workspace:)

    described_class.perform_now

    aggregate_failures do
      expect(document.reload.body.to_plain_text).to include("Rewritten notes")
      expect(stored_nodes(document).map { named_by(it) }).to eq([ rehomed, added ])
      expect(document.stored_files).to contain_exactly(rehomed, added)
    end
  end

  describe "a model that is not a document" do
    def define_writer(name, parent = ApplicationRecord, field: :entries, encrypted: false, &body)
      stub_const(name, Class.new(parent) do
        self.table_name = "test_holders"
        include WritesRichTextFiles

        belongs_to :workspace, optional: true
        has_rich_text(field, encrypted:)
        writes_rich_text_files field
        class_eval(&body) if body
      end)
    end

    def embedding(*blobs) = "<p>Field notes</p>#{blobs.map { ActionText::Attachment.from_attachable(it).to_html }.join}"

    def rehome_fully = perform_enqueued_jobs(only: [ described_class, StoredFile::ProcessJob ]) { described_class.perform_now }

    def files_named(text) = text.body.fragment.find_all("action-text-attachment").map { named_by(it) }

    def stored_body(rich_text) = ActionText::RichText.connection.select_value("SELECT body FROM action_text_rich_texts WHERE id = #{rich_text.id}")

    it "has its plain text's images moved onto files it holds" do
      logbook = define_writer("Logbook").create!(entries: embedding(bare_blob), workspace: create(:workspace))

      rehome_fully

      aggregate_failures do
        expect(files_named(logbook.reload.entries)).to eq([ logbook.stored_files.sole ])
        expect(logbook.entries.embeds).to be_empty
        expect(StoredFile.legacy_rows_remaining).to eq(0)
      end
    end

    it "has its encrypted text's images moved, and the column still holds ciphertext" do
      diary = define_writer("Diary", encrypted: true).create!(entries: embedding(bare_blob), workspace: create(:workspace))

      rehome_fully

      aggregate_failures do
        expect(files_named(diary.reload.entries)).to eq([ diary.stored_files.sole ])
        expect(diary.entries.to_plain_text).to include("Field notes")
        expect(diary.entries.embeds).to be_empty
        expect(stored_body(diary.entries)).not_to include("Field notes")
        expect(diary.entries.encrypted_attribute?(:body)).to be(true)
      end
    end

    it "keeps its encrypted text and its file when this job and the purge overtake a save, which is refused and then taken" do
      diary = define_writer("Diary", encrypted: true).create!(entries: embedding(bare_blob), workspace: create(:workspace))
      posted = "<p>Edited</p>#{diary.entries.body.to_html}"
      described_class.perform_now
      stored_file = diary.stored_files.sole
      writer = create(:user)
      # The new-file budget is spent last before the write takes its lock, after it has read its nodes.
      allow(StoredFile::NewFileBudget).to receive(:spend).once.and_wrap_original do |spend, *args|
        process_rehomed_files
        described_class.perform_now
        perform_enqueued_jobs(only: ActiveStorage::PurgeJob)
        spend.call(*args)
      end

      refused = Diary.find(diary.id).write(posted, by: writer, workspace: diary.workspace)

      aggregate_failures do
        expect(refused.errors.details[:entries]).to eq([ { error: :file_changed } ])
        expect(diary.reload.entries.to_plain_text).not_to include("Edited")
        expect(files_named(diary.entries)).to eq([ stored_file ])
        expect(stored_file.reload).to have_attributes(state: "ready", holder: diary)
      end

      allow(StoredFile::NewFileBudget).to receive(:spend).and_call_original
      saved = Diary.find(diary.id).write(posted, by: writer, workspace: diary.workspace)

      expect(saved.errors).to be_empty
      expect(diary.reload.entries.to_plain_text).to include("Edited")
      expect(files_named(diary.entries)).to eq([ stored_file ])
    end

    it "is not validated, called back or marked as edited, while its text's own time moves" do
      callbacks = []
      define_writer("Logbook") do
        validate(on: :update) { errors.add(:base, "is closed") }
        after_update { callbacks << :update }
        after_touch { callbacks << :touch }
        after_commit(on: :update) { callbacks << :commit }
      end
      logbook = travel_to(2.days.ago) { Logbook.create!(entries: embedding(bare_blob), workspace: create(:workspace)) }
      edited_at = logbook.reload.updated_at
      callbacks.clear

      rehome_fully

      aggregate_failures do
        expect(files_named(logbook.reload.entries)).to eq([ logbook.stored_files.sole ])
        expect(callbacks).to be_empty
        expect(logbook.updated_at).to eq(edited_at)
        expect(logbook.entries.updated_at).to be > 1.day.ago
      end
    end

    it "is reached when its default scope hides it" do
      define_writer("Logbook") { default_scope { where.not(workspace_id: nil).where("1 = 0") } }
      logbook = Logbook.create!(entries: embedding(bare_blob), workspace: create(:workspace))

      rehome_fully

      expect(StoredFile.where(holder_type: "Logbook", holder_id: logbook.id).sole.state).to eq("ready")
      expect(StoredFile.legacy_rows_remaining).to eq(0)
    end

    it "is found through its base class's name, whether the base class or only the subclass writes files" do
      define_writer("Entry")
      stub_const("FieldEntry", Class.new(Entry))
      stub_const("Post", Class.new(ApplicationRecord) { self.table_name = "test_holders" })
      define_writer("FieldPost", Post)
      workspace = create(:workspace)
      holders = [ FieldEntry, FieldPost ].map { it.create!(entries: embedding(bare_blob), workspace:) }

      rehome_fully

      aggregate_failures do
        expect(holders.map { it.entries.record_type }).to eq(%w[Entry Post])
        expect(holders.map { files_named(it.reload.entries) }).to eq(holders.map { [ it.stored_files.sole ] })
        expect(StoredFile.legacy_rows_remaining).to eq(0)
      end
    end

    it "is passed over when its body is empty though it still embeds a blob, and the next is re-homed" do
      define_writer("Logbook")
      workspace = create(:workspace)
      emptied, after = Array.new(2) { Logbook.create!(entries: embedding(bare_blob), workspace:) }
      emptied.entries.update_column(:body, nil)
      allow(Rails.error).to receive(:report)

      rehome_fully

      expect(files_named(after.reload.entries)).to eq([ after.stored_files.sole ])
      expect(Rails.error).not_to have_received(:report)
    end

    it "is named by type and id when its text can't be read, with no word of the text, and the next is re-homed" do
      define_writer("Diary", encrypted: true)
      workspace = create(:workspace)
      unreadable, after = Array.new(2) { Diary.create!(entries: embedding(bare_blob), workspace:) }
      ActionText::RichText.where(id: unreadable.entries.id).update_all(body: "{Passphrase")
      reports = []
      allow(Rails.error).to receive(:report) { |error, **options| reports << [ error, options ] }

      rehome_fully

      error, options = reports.first
      aggregate_failures do
        expect(error.message).to eq("ActiveRecord::Encryption::Errors::Decryption")
        expect(error.backtrace).to be_present
        expect([ error.full_message, error.cause.inspect ].join).not_to include("Passphrase")
        expect(options).to eq(context: { record_type: "Diary", record_id: unreadable.id })
        expect(files_named(after.reload.entries)).to eq([ after.stored_files.sole ])
      end
    end
  end

  describe "SQLite's write lock" do
    # The example's own transaction would hold the lock throughout, so this one runs without.
    self.use_transactional_tests = false

    def lock_held?
      other = SQLite3::Database.new(ApplicationRecord.connection_db_config.database)
      other.transaction(:immediate) { false }
    rescue SQLite3::BusyException
      true
    ensure
      other&.close
    end

    it "is taken before a text is read, so no one's save lands between the read and the write" do
      held = []
      stub_const("Logbook", Class.new(ApplicationRecord) do
        self.table_name = "test_holders"
        include WritesRichTextFiles

        has_rich_text :entries
        writes_rich_text_files :entries
      end)
      logbook = Logbook.create!(entries: ActionText::Attachment.from_attachable(bare_blob).to_html)
      held_before = lock_held?
      probe = method(:lock_held?)
      Logbook.after_find { held << probe.call }

      described_class.perform_now

      expect([ held_before, held ]).to eq([ false, [ true ] ])
    ensure
      logbook&.entries&.embeds&.each(&:purge)
      logbook&.destroy!
    end
  end
end
