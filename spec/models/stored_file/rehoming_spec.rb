require "rails_helper"

RSpec.describe StoredFile do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def blob_from_before(bytes = fixture_bytes("gps.jpg"), filename: "chart.jpg", content_type: "image/jpeg")
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename:, content_type:)
  end

  def body_naming(*attachables) = attachables.map { |attachable| ActionText::Attachment.from_attachable(attachable).to_html }.join

  def resource_embedding(*blobs, **attributes)
    create(:resource, **attributes).tap { |resource| resource.resourceable.update!(body: body_naming(*blobs)) }
  end

  describe "rehoming" do
    describe ".rehome_blob!" do
      it "makes the blob's bytes a processing stored file the document holds, in its workspace, with no uploader" do
        blob = blob_from_before
        resource = resource_embedding(blob)

        stored_file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(stored_file.reload).to have_attributes(holder: resource.resourceable, uploader: nil, workspace: resource.project.workspace,
                                                      kind: "image", state: "processing")
        expect(stored_file).to be_upload_sealed
        expect(stored_file.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
      end

      it "keeps no row when storage refuses the bytes, so it makes the file once storage takes them" do
        blob = blob_from_before
        document = resource_embedding(blob).resourceable
        refuse_sealed_bytes

        expect { StoredFile.rehome_blob!(blob, holder: document) }.to raise_error(Errno::ENOSPC)
        expect(StoredFile.where(holder: document)).to be_empty

        accept_sealed_bytes
        made = StoredFile.rehome_blob!(blob, holder: document)
        expect(made.reload.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
      end

      it "leaves the old blob as the only file in storage holding its bytes" do
        with_own_storage do |root|
          blob = blob_from_before
          resource = resource_embedding(blob)

          StoredFile.rehome_blob!(blob, holder: resource.resourceable)

          expect(files_under(root).size).to eq(2)
          expect(files_holding(fixture_bytes("gps.jpg"), root)).to eq([ blob.service.path_for(blob.key) ])
        end
      end

      it "serves the processed file's original to nobody, while its document's readers still see the cleaned file" do
        project = create(:project, clientside_enabled: true)
        blob = blob_from_before
        resource = resource_embedding(blob, project:, status: "published", shared_with_client: true)
        client = create(:client_access, project:).user
        stored_file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        stored_file.process(stored_file.revision)

        readers = [ resource.created_by, client ]

        expect(stored_file.reload.state).to eq("ready")
        expect(readers.map { |reader| stored_file.original_for?(reader) }).to eq([ false, false ])
        expect(readers.map { |reader| stored_file.visible_to?(reader) }).to eq([ true, true ])
      end

      it "re-homes a copy pasted from another workspace once the uploading workspace removes its own, with no uploader and no original for anyone" do
        blob = blob_from_before
        owner = resource_embedding(blob)
        pasted_into = resource_embedding(blob)
        owner.resourceable.update!(body: "<p>The figure is gone</p>")

        stored_file = StoredFile.rehome_blob!(blob, holder: pasted_into.resourceable)

        expect(stored_file.uploader).to be_nil
        expect([ pasted_into.created_by, owner.created_by ].map { |user| stored_file.original_for?(user) }).to eq([ false, false ])
      end

      it "re-homes a copy pasted from another workspace once the uploading workspace's rich text is destroyed, with no uploader and no original for anyone" do
        blob = blob_from_before
        owner = resource_embedding(blob)
        pasted_into = resource_embedding(blob)
        owner.resourceable.body.destroy!

        stored_file = StoredFile.rehome_blob!(blob, holder: pasted_into.resourceable)

        expect(stored_file.uploader).to be_nil
        expect([ pasted_into.created_by, owner.created_by ].map { |user| stored_file.original_for?(user) }).to eq([ false, false ])
      end

      it "enqueues processing at the new file's revision" do
        blob = blob_from_before
        resource = resource_embedding(blob)

        stored_file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision)
      end

      it "returns the same stored file, processed since, and enqueues nothing more, when the same blob is re-homed again for the same document" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        first = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        first.process(first.revision)
        clear_enqueued_jobs

        again = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(again).to eq(first)
        expect(again.state).to eq("ready")
        expect(StoredFile.where(holder: resource.resourceable).count).to eq(1)
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      def named_in(document) = stored_nodes(document).map { |node| GlobalID::Locator.locate_signed(node["sgid"], for: ActionText::Attachable::LOCATOR_NAME) }

      %w[cleaner_unavailable stuck].each do |failure|
        it "retries the file re-homed earlier that failed as #{failure} in place, so a body naming it still names it" do
          blob = blob_from_before
          resource = resource_embedding(blob)
          failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
          failed.update!(state: "failed", failure:)
          failed.upload.purge
          resource.resourceable.update!(body: body_naming(blob, failed))
          clear_enqueued_jobs

          retried = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

          expect([ retried.id, retried.state, retried.revision ]).to eq([ failed.id, "processing", failed.revision + 1 ])
          expect(retried.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
          expect(named_in(resource.resourceable)).to eq([ blob, failed ])
          expect(StoredFile::ProcessJob).to have_been_enqueued.with(retried, retried.revision)
        end
      end

      def refused_once_its_key_was_lost(blob, holder)
        allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ "a" * 32 ])
        StoredFile.rehome_blob!(blob, holder:).tap do |stored_file|
          allow(ActiveRecord::Encryption.config).to receive(:primary_key).and_return([ "b" * 32 ])
          stored_file.process(stored_file.revision)
        end
      end

      it "leaves the old blob as the only file in storage holding its bytes when it retries" do
        with_own_storage do |root|
          blob = blob_from_before
          resource = resource_embedding(blob)
          failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
          failed.fail_unavailable!(failed.revision)

          StoredFile.rehome_blob!(blob, holder: resource.resourceable)

          expect(failed.reload).to be_upload_sealed
          expect(files_holding(fixture_bytes("gps.jpg"), root)).to eq([ blob.service.path_for(blob.key) ])
        end
      end

      it "seals the blob afresh under the newest key for a file refused once its upload's key was lost, and makes it ready" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        failed = refused_once_its_key_was_lost(blob, resource.resourceable)
        kept = failed.reload.upload.blob
        expect(failed).to have_attributes(state: "failed", failure: "source_unreadable", owner: nil)

        perform_enqueued_jobs { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }

        expect(failed.reload).to have_attributes(state: "ready", failure: nil, original_key_fingerprint: StoredFile::Original.fingerprints.last)
        expect(failed.opened_original.read).to eq(fixture_bytes("gps.jpg"))
        expect(ActiveStorage::Blob.exists?(kept.id)).to be(false)
        expect(ActiveStorage::Blob.exists?(blob.id)).to be(true)
        expect(StoredFile::Original.unreadable_count).to eq(0)
      end

      it "leaves a file whose upload's key is missing alone once its retries are spent" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        failed = refused_once_its_key_was_lost(blob, resource.resourceable).reload
        failed.update!(details: failed.details.merge("rehoming_retries" => StoredFile::Rehoming::MAX_REHOMING_RETRIES, "rehoming_retried_at" => Time.current.iso8601))

        StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(failed.reload).to have_attributes(state: "failed", failure: "source_unreadable")
        expect(failed).to be_upload_key_missing
      end

      it "leaves a file alone that is unreadable though its key is held" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        File.binwrite(failed.upload.blob.service.path_for(failed.upload.blob.key), "x" * 64)
        failed.process(failed.revision)

        StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(failed.reload).to have_attributes(state: "failed", failure: "source_unreadable")
      end

      it "cleans a file that has an original again from that original, reading nothing of the old blob and sealing nothing" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        failed.process(failed.revision)
        original = failed.reload.original.blob
        failed.update!(state: "failed", failure: "cleaner_unavailable")
        allow(blob.service).to receive(:download).and_call_original

        perform_enqueued_jobs { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }

        expect(failed.reload).to have_attributes(state: "ready", failure: nil)
        expect([ failed.original.blob, failed.upload.attached? ]).to eq([ original, false ])
        expect(blob.service).not_to have_received(:download).with(blob.key)
      end

      it "never seals the old blob again for a failed file whose original was removed, even read before the removal" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        failed.fail_unavailable!(failed.revision)
        read_before = StoredFile.find(failed.id)
        failed.remove_original!
        clear_enqueued_jobs

        again = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(again).to eq(failed)
        expect(read_before.retry_rehoming(blob)).to be(false)
        expect(failed.reload).to have_attributes(state: "failed", revision: 0, original_key_fingerprint: nil)
        expect(failed.upload).not_to be_attached
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "leaves a failed file as it was, its retry unspent, when the old blob's bytes are gone" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        failed.fail_unavailable!(failed.revision)
        blob.service.delete(blob.key)
        clear_enqueued_jobs

        StoredFile.transaction do
          expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }.to raise_error(ActiveStorage::FileNotFoundError)
        end

        expect(failed.reload).to have_attributes(state: "failed", failure: "cleaner_unavailable", revision: 0)
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "deletes the plain copy of the blob once it is sealed, and when sealing fails" do
        copies = []
        allow(Tempfile).to receive(:create).and_wrap_original do |original, *args, **options, &block|
          original.call(*args, **options) do |file|
            copies << file.path if args.first == "rehomed"
            block.call(file)
          end
        end
        blob = blob_from_before
        resource = resource_embedding(blob)
        failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        failed.fail_unavailable!(failed.revision)
        allow(StoredFile::Original).to receive(:key).and_raise(ActiveRecord::Encryption::Errors::Configuration)

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }.to raise_error(ActiveRecord::Encryption::Errors::Configuration)

        expect(copies.size).to eq(2)
        expect(copies.select { File.exist?(it) }).to be_empty
      end

      it "streams the blob in pieces when it retries, never reading it whole" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        failed.update!(state: "failed", failure: "stuck")
        whole_reads = 0
        allow(ActiveStorage::Blob.service).to receive(:download).and_wrap_original do |original, *args, **options, &chunk|
          whole_reads += 1 unless chunk
          original.call(*args, **options, &chunk)
        end

        StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(whole_reads).to eq(0)
        expect(failed.reload.state).to eq("processing")
      end

      it "retries in place a copy that carries the blob it came from, so the body naming the copy still names it" do
        blob = blob_from_before
        source = resource_embedding(blob)
        rehomed = StoredFile.rehome_blob!(blob, holder: source.resourceable)
        rehomed.process(rehomed.revision)
        document = create(:resource, project: source.project).resourceable
        copy = rehomed.reload.copy_for(holder: document, workspace: source.project.workspace, by: create(:user))
        copy.update!(state: "failed", failure: "cleaner_unavailable")
        document.update!(body: body_naming(copy))

        retried = StoredFile.rehome_blob!(blob, holder: document)

        expect([ retried.id, retried.state ]).to eq([ copy.id, "processing" ])
        expect(named_in(document)).to eq([ copy ])
      end

      it "retries nothing, and enqueues nothing, when another caller moved the file on since it was read" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        stale = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        stale.update!(state: "failed", failure: "stuck")
        StoredFile.where(id: stale.id).update_all(state: "processing", failure: nil, revision: stale.revision + 1)
        clear_enqueued_jobs

        retried = stale.retry_rehoming(blob)

        expect(retried).to be(false)
        expect(stale.reload.revision).to eq(stale.revision)
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "leaves the file failed for good on the fourth meeting, once three retries have failed too" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        stored_file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        3.times do
          stored_file.update!(state: "failed", failure: "stuck")
          stored_file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        end
        stored_file.update!(state: "failed", failure: "stuck")
        clear_enqueued_jobs

        fourth = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect([ fourth.id, fourth.state, fourth.failure ]).to eq([ stored_file.id, "failed", "stuck" ])
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "keeps the file re-homed earlier that processing refused for good, and makes no fresh one" do
        blob = blob_from_before("notes", filename: "chart.jpg", content_type: "image/jpeg")
        resource = resource_embedding(blob)
        refused = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        refused.process(refused.revision)
        clear_enqueued_jobs

        again = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect([ again, again.state, again.failure ]).to eq([ refused, "failed", "not_allowed" ])
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "makes another document its own stored file from the same blob" do
        blob = blob_from_before
        first = resource_embedding(blob)
        second = resource_embedding(blob, project: first.project)
        held_by_first = StoredFile.rehome_blob!(blob, holder: first.resourceable)

        held_by_second = StoredFile.rehome_blob!(blob, holder: second.resourceable)

        expect(held_by_second).not_to eq(held_by_first)
        expect(held_by_second.holder).to eq(second.resourceable)
      end

      it "makes a PDF blob a PDF stored file" do
        blob = blob_from_before(fixture_bytes("sample.pdf"), filename: "report.pdf", content_type: "application/pdf")
        resource = resource_embedding(blob)

        stored_file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(stored_file).to have_attributes(kind: "pdf", state: "processing")
        expect(stored_file.opened_upload.read).to eq(blob.download)
      end

      it "refuses a blob of no type a document upload takes, and makes no stored file" do
        blob = blob_from_before("notes", filename: "notes.txt", content_type: "text/plain")
        resource = resource_embedding(blob)

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }
          .to raise_error(StoredFile::Rehoming::NotRehomable)
        expect(StoredFile.count).to eq(0)
      end

      it "makes an image of an SVG blob, held and processing like any other" do
        blob = blob_from_before("<svg xmlns='http://www.w3.org/2000/svg'/>", filename: "mark.svg", content_type: "image/svg+xml")
        resource = resource_embedding(blob)

        stored_file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect([ stored_file.kind, stored_file.state, stored_file.holder ]).to eq([ "image", "processing", resource.resourceable ])
      end

      it "refuses a holder whose model does not write rich text files, by name, and makes no stored file" do
        blob = blob_from_before
        resource_embedding(blob)
        user = create(:user)

        expect { StoredFile.rehome_blob!(blob, holder: user) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /User does not write rich text files/)
        expect(StoredFile.count).to eq(0)
      end

      it "refuses a document that is no resource's, which has no workspace" do
        blob = blob_from_before
        document = create(:document, body: body_naming(blob))

        expect { StoredFile.rehome_blob!(blob, holder: document) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /no workspace/)
      end

      it "refuses another document's blob, which this document's saved body does not embed, while that document re-homes it" do
        blob = blob_from_before
        owner = resource_embedding(blob)
        other = resource_embedding(blob_from_before, project: owner.project)

        expect { StoredFile.rehome_blob!(blob, holder: other.resourceable) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /not embedded/)
        expect(StoredFile.rehome_blob!(blob, holder: owner.resourceable).holder).to eq(owner.resourceable)
      end

      it "refuses a blob embedded nowhere" do
        blob = blob_from_before
        resource = create(:resource)

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /not embedded/)
        expect(StoredFile.count).to eq(0)
      end

      it "refuses a blob any other workspace's body embeds, in both workspaces, failing closed" do
        blob = blob_from_before
        owner = resource_embedding(blob)
        pasted_into = resource_embedding(blob)

        expect { StoredFile.rehome_blob!(blob, holder: pasted_into.resourceable) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /not embedded/)
        expect { StoredFile.rehome_blob!(blob, holder: owner.resourceable) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /not embedded/)
      end

      it "refuses a stored file's own blobs, its file and its original, even when a body embeds them, while a blob from before re-homes" do
        resource = create(:resource)
        stored_file = ready_stored_file(workspace: resource.project.workspace, holder: create(:resource, project: resource.project).resourceable)
        legacy = blob_from_before
        resource.resourceable.update!(body: body_naming(stored_file.file.blob, stored_file.original.blob, legacy))
        document = resource.resourceable

        expect { StoredFile.rehome_blob!(stored_file.file.blob, holder: document) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /not embedded/)
        expect { StoredFile.rehome_blob!(stored_file.original.blob, holder: document) }
          .to raise_error(StoredFile::Rehoming::NotRehomable)
        expect(StoredFile.rehome_blob!(legacy, holder: document).holder).to eq(document)
      end

      it "refuses a blob a rich text that is no document's embeds as well" do
        blob = blob_from_before
        ActionText::RichText.create!(record: create(:project), name: "body", body: body_naming(blob))
        resource = resource_embedding(blob)

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /not embedded/)
      end

      it "refuses a blob another kind of record attaches under the same name and id as a body here" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        ActiveStorage::Attachment.insert!({ record_type: "User", record_id: resource.resourceable.body.id, name: "embeds", blob_id: blob.id, created_at: Time.current })

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /not embedded/)
      end

      it "refuses a blob embedded by another kind of record's rich text whose id matches a document here" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        now = Time.current
        ActionText::RichText.insert!({ record_type: "Project", record_id: resource.resourceable.id, name: "body", body: "", created_at: now, updated_at: now })
        rich_text_id = ActionText::RichText.find_by!(record_type: "Project", record_id: resource.resourceable.id).id
        ActiveStorage::Attachment.insert!({ record_type: "ActionText::RichText", record_id: rich_text_id, name: "embeds", blob_id: blob.id, created_at: now })

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /not embedded/)
      end

      it "refuses a blob another record attaches as well, such as an avatar" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        ActiveStorage::Attachment.create!(record: create(:user), name: "avatar", blob:)

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }
          .to raise_error(StoredFile::Rehoming::NotRehomable, /not embedded/)
      end

      it "still returns the file already made once the document's body no longer embeds the blob, as when an old form is posted again" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        first = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        resource.resourceable.update!(body: body_naming(first))

        again = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(again).to eq(first)
      end

      it "refuses as not re-homable, reading nothing and storing nothing, a blob over its file type's size" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        allow(blob).to receive(:byte_size).and_return(StoredFiles.config.image[:size] + 1)
        allow(ActiveStorage::Blob.service).to receive(:download).and_call_original

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }.to raise_error(StoredFile::Rehoming::NotRehomable)
        expect(StoredFile.count).to eq(0)
        expect(ActiveStorage::Blob.service).not_to have_received(:download)
      end

      it "keeps the blob's own name as the file's filename detail" do
        blob = blob_from_before(filename: "chart.jpg")
        resource = resource_embedding(blob)

        stored_file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(stored_file.reload.details).to include("filename" => "chart.jpg")
      end
    end

    describe "a holder that is not a document" do
      # Over the documents table, so no migration is needed. Each record is told what it answers; unset, the defaults answer.
      def define_logbook(encrypted: false)
        stub_const("Logbook", Class.new(ApplicationRecord) do
          self.table_name = "documents"
          include WritesRichTextFiles

          has_rich_text(:entries, encrypted:)
          has_rich_text :summary
          writes_rich_text_files :entries
          attr_accessor :workspace, :neighbours, :sender, :hidden

          def rehoming_neighbours(workspace) = neighbours || super
          def rehomed_uploader(blob) = sender || super
          def stored_file_visible_to?(user, stored_file) = !hidden && super
        end)
      end

      def define_checklist
        stub_const("Checklist", Class.new(ApplicationRecord) do
          self.table_name = "documents"
          include WritesRichTextFiles

          has_rich_text :steps
          has_rich_text :summary
          writes_rich_text_files :steps
        end)
      end

      def define_plain_note
        stub_const("PlainNote", Class.new(ApplicationRecord) do
          self.table_name = "documents"
          has_rich_text :steps
        end)
      end

      def legacy_video = blob_from_before("video bytes", filename: "walk.mp4", content_type: "video/mp4")

      def videos_taken
        switch_video_on
        allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
      end

      def expect_refused(blob, holder)
        expect { StoredFile.rehome_blob!(blob, holder:) }.to raise_error(StoredFile::Rehoming::NotRehomable, /not embedded/)
        expect(StoredFile.where(holder:)).to be_empty
      end

      it "holds the file in the workspace and with the uploader it answers" do
        blob = blob_from_before
        sender = create(:user)
        workspace = create(:workspace)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace:, sender:)

        stored_file = StoredFile.rehome_blob!(blob, holder: logbook)

        expect(stored_file.reload).to have_attributes(holder: logbook, workspace:, uploader: sender, kind: "image", state: "processing")
        expect(stored_file.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
      end

      it "answers nobody as the uploader unless it says otherwise, so nobody gets the original" do
        blob = blob_from_before
        workspace = create(:workspace)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace:)

        perform_enqueued_jobs { StoredFile.rehome_blob!(blob, holder: logbook) }

        expect(logbook.stored_files.sole).to have_attributes(state: "ready", uploader: nil)
        expect(logbook.stored_files.sole.original_for?(create(:user))).to be(false)
      end

      it "re-homes a blob its encrypted text embeds" do
        blob = blob_from_before
        logbook = define_logbook(encrypted: true).create!(entries: body_naming(blob), workspace: create(:workspace))

        stored_file = StoredFile.rehome_blob!(blob, holder: logbook)

        expect(stored_file.holder).to eq(logbook)
      end

      it "re-homes a blob that the written text of its neighbours, of either model, embeds as well" do
        blob = blob_from_before
        beside = define_logbook.create!(entries: body_naming(blob))
        checklist = define_checklist.create!(steps: body_naming(blob))
        logbook = Logbook.create!(entries: body_naming(blob), workspace: create(:workspace), neighbours: [ Logbook.where(id: beside.id), Checklist.where(id: checklist.id) ])

        stored_file = StoredFile.rehome_blob!(blob, holder: logbook)

        expect(stored_file.holder).to eq(logbook)
      end

      it "never loads its neighbours" do
        blob = blob_from_before
        neighbours = define_checklist.where(id: Checklist.create!.id)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace), neighbours: [ neighbours ])

        StoredFile.rehome_blob!(blob, holder: logbook)

        expect(neighbours).not_to be_loaded
      end

      it "takes neighbours answered with columns of their own" do
        blob = blob_from_before
        checklist = define_checklist.create!(steps: body_naming(blob))
        neighbours = Checklist.where(id: checklist.id).select(:id, :created_at)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace), neighbours: [ neighbours ])

        stored_file = StoredFile.rehome_blob!(blob, holder: logbook)

        expect(stored_file.holder).to eq(logbook)
      end

      it "refuses a blob shared with any other record while it answers no neighbours" do
        blob = blob_from_before
        define_logbook.create!(entries: body_naming(blob))
        logbook = Logbook.create!(entries: body_naming(blob), workspace: create(:workspace))

        expect_refused(blob, logbook)
      end

      it "refuses a blob embedded by a record of its neighbours' model that is not one of them" do
        blob = blob_from_before
        neighbour = define_checklist.create!(steps: body_naming(blob))
        Checklist.create!(steps: body_naming(blob))
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace), neighbours: [ Checklist.where(id: neighbour.id) ])

        expect_refused(blob, logbook)
      end

      it "refuses a blob another workspace's document embeds" do
        blob = blob_from_before
        resource_embedding(blob)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace))

        expect_refused(blob, logbook)
      end

      it "refuses a blob a neighbour embeds outside its written text" do
        blob = blob_from_before
        neighbour = define_checklist.create!(steps: body_naming(blob), summary: body_naming(blob))
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace), neighbours: [ Checklist.where(id: neighbour.id) ])

        expect_refused(blob, logbook)
      end

      it "refuses a blob a neighbour's written text attaches under another name" do
        blob = blob_from_before
        neighbour = define_checklist.create!(steps: "<p>Steps</p>")
        ActiveStorage::Attachment.create!(record: neighbour.steps, name: "cover", blob:)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace), neighbours: [ Checklist.where(id: neighbour.id) ])

        expect_refused(blob, logbook)
      end

      it "refuses a blob embedded by a neighbour whose model does not write rich text files" do
        blob = blob_from_before
        neighbour = define_plain_note.create!(steps: body_naming(blob))
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace), neighbours: [ PlainNote.where(id: neighbour.id) ])

        expect_refused(blob, logbook)
      end

      it "refuses a blob another kind of record attaches, such as an avatar" do
        blob = blob_from_before
        ActiveStorage::Attachment.create!(record: create(:user), name: "avatar", blob:)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace))

        expect_refused(blob, logbook)
      end

      it "refuses a blob that its other rich text embeds, alone or beside its written text" do
        outside = blob_from_before
        both = blob_from_before
        logbook = define_logbook.create!(entries: body_naming(both), summary: body_naming(outside, both), workspace: create(:workspace))

        [ outside, both ].each { |blob| expect_refused(blob, logbook) }
      end

      it "refuses a blob that only its unsaved text embeds" do
        blob = blob_from_before
        logbook = define_logbook.create!(entries: "<p>Agenda</p>", workspace: create(:workspace))
        logbook.entries = body_naming(blob)

        expect_refused(blob, logbook)
      end

      it "refuses every blob while it has no workspace" do
        blob = blob_from_before
        logbook = define_logbook.create!(entries: body_naming(blob))

        expect { StoredFile.rehome_blob!(blob, holder: logbook) }.to raise_error(StoredFile::Rehoming::NotRehomable, /no workspace/)
      end

      it "has no workspace when its model names none" do
        checklist = define_checklist.create!

        expect(checklist.rehoming_workspace).to be_nil
      end

      it "gives the uploader it answers the original once the file is ready, and nobody else" do
        blob = blob_from_before
        sender = create(:user)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace), sender:)

        perform_enqueued_jobs { StoredFile.rehome_blob!(blob, holder: logbook) }

        stored_file = logbook.stored_files.sole
        expect(stored_file.state).to eq("ready")
        expect([ sender, create(:user) ].map { |user| stored_file.original_for?(user) }).to eq([ true, false ])
        expect([ sender, create(:user) ].map { |user| StoredFilePolicy.new(user, stored_file).original? }).to eq([ true, false ])
      end

      it "shows the uploader it answers nothing while it does not let them see the file" do
        blob = blob_from_before
        sender = create(:user)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace), sender:)
        stored_file = StoredFile.rehome_blob!(blob, holder: logbook)
        policy = StoredFilePolicy.new(sender, stored_file)
        asked = %i[show? original? preview? update?]
        seen = [ *asked.map { policy.public_send(it) }, stored_file.original_for?(sender) ]

        logbook.hidden = true

        expect(seen).to eq([ true ] * 5)
        expect([ *asked.map { policy.public_send(it) }, stored_file.original_for?(sender) ]).to eq([ false ] * 5)
      end

      it "takes an uploader deleted since, or never saved, as nobody, and saves no one" do
        deleted = create(:user).tap(&:destroy!)
        unsaved = build(:user)
        define_logbook
        people = User.count

        uploaders = [ deleted, unsaved ].map do |sender|
          blob = blob_from_before
          StoredFile.rehome_blob!(blob, holder: Logbook.create!(entries: body_naming(blob), workspace: create(:workspace), sender:)).uploader
        end

        expect(uploaders).to eq([ nil, nil ])
        expect(unsaved).not_to be_persisted
        expect(User.count).to eq(people)
      end

      it "re-homes more of one uploader's videos than may wait at once" do
        videos_taken
        sender = create(:user)
        blobs = Array.new(StoredFile::VIDEOS_WAITING_LIMIT + 1) { legacy_video }
        logbook = define_logbook.create!(entries: body_naming(*blobs), workspace: create(:workspace), sender:)

        blobs.each { |blob| StoredFile.rehome_blob!(blob, holder: logbook) }

        expect(logbook.stored_files.pluck(:state, :uploader_id)).to eq([ [ "processing", sender.id ] ] * blobs.size)
      end

      it "still counts those videos when their uploader sends another, or has one cleaned again" do
        videos_taken
        sender = create(:user)
        blobs = Array.new(StoredFile::VIDEOS_WAITING_LIMIT + 1) { legacy_video }
        logbook = define_logbook.create!(entries: body_naming(*blobs), workspace: create(:workspace), sender:)
        first, * = blobs.map { |blob| StoredFile.rehome_blob!(blob, holder: logbook) }
        first.update!(state: "failed", failure: "cleaner_unavailable")

        another = build(:stored_file, kind: "video", uploader: sender)

        expect(another).not_to be_valid
        expect(another).to be_waiting_refused
        expect { first.reload.reprocess!(by: sender) }.to raise_error(ActiveRecord::RecordInvalid)
        expect(first.reload.state).to eq("failed")
      end

      it "keeps no file when its bytes cannot be sealed" do
        blob = blob_from_before
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: create(:workspace), sender: create(:user))
        allow(StoredFile::Original).to receive(:key).and_raise(ActiveRecord::Encryption::Errors::Configuration)

        expect { StoredFile.rehome_blob!(blob, holder: logbook) }.to raise_error(ActiveRecord::Encryption::Errors::Configuration)
        expect(StoredFile.count).to eq(0)
      end

      it "re-homes on its first save, and names the file on the first save after it is ready" do
        blob = blob_from_before
        project = create(:project)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: project.workspace)
        html = body_naming(blob)

        perform_enqueued_jobs { logbook.write(html, by: project.created_by, workspace: project.workspace) }
        written = logbook.reload.write(html, by: project.created_by, workspace: project.workspace)

        expect(written.errors.details).to be_empty
        stored_file = logbook.stored_files.sole
        expect(stored_file.state).to eq("ready")
        expect(logbook.reload.entries.body.fragment.find_all("action-text-attachment").sole["sgid"]).to eq(stored_file.attachable_sgid)
      end

      it "looks up no blob to say whether a file that was never re-homed belongs to its text" do
        logbook = define_logbook.create!(entries: "<p>Agenda</p>")
        logo = create(:stored_file, holder: logbook)
        in_text = nil

        queries = count_queries_touching("active_storage_attachments") { in_text = logbook.stored_file_in_rich_text?(logo) }

        expect(in_text).to be(false)
        expect(queries).to eq(0)
      end

      it "releases the re-homed file when the text is saved without it, though the saved text still names its blob" do
        blob = blob_from_before
        project = create(:project)
        logbook = define_logbook.create!(entries: body_naming(blob), workspace: project.workspace)
        logbook.write(body_naming(blob), by: project.created_by, workspace: project.workspace)
        held = logbook.stored_files.count

        logbook.reload.write("<p>No figures now</p>", by: project.created_by, workspace: project.workspace)

        expect([ held, logbook.stored_files.count ]).to eq([ 1, 0 ])
      end
    end

    describe "a legacy video" do
      def legacy_video = blob_from_before("video bytes", filename: "walk.mp4", content_type: "video/mp4")

      def downloads_watched = allow(ActiveStorage::Blob.service).to receive(:download).and_call_original

      it "is refused as not re-homable, read from nowhere, while the app has video off" do
        blob = legacy_video
        resource = resource_embedding(blob)
        downloads_watched

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }.to raise_error(StoredFile::Rehoming::NotRehomable)
        expect(ActiveStorage::Blob.service).not_to have_received(:download)
      end

      it "is refused as not re-homable, read from nowhere, when it is over its workspace's video size" do
        switch_video_on
        blob = legacy_video
        resource = resource_embedding(blob)
        resource.project.workspace.update!(file_limits: { "video" => { "size" => blob.byte_size - 1 } })
        downloads_watched

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }.to raise_error(StoredFile::Rehoming::NotRehomable)
        expect(ActiveStorage::Blob.service).not_to have_received(:download)
      end

      it "is never read when its document is saved, again and again, while it is over the size" do
        switch_video_on
        blob = legacy_video
        resource = resource_embedding(blob)
        resource.project.workspace.update!(file_limits: { "video" => { "size" => blob.byte_size - 1 } })
        downloads_watched
        body = resource.resourceable.body.body.to_html

        2.times { resource.resourceable.write(body, by: resource.created_by, workspace: resource.project.workspace) }

        expect(ActiveStorage::Blob.service).not_to have_received(:download)
        expect(resource.resourceable.stored_files).to be_empty
      end

      it "is re-homed at its size, streamed in pieces rather than read whole" do
        switch_video_on
        allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
        blob = legacy_video
        resource = resource_embedding(blob)
        resource.project.workspace.update!(file_limits: { "video" => { "size" => blob.byte_size } })
        whole_reads = 0
        allow(ActiveStorage::Blob.service).to receive(:download).and_wrap_original do |original, *args, **options, &chunk|
          whole_reads += 1 unless chunk
          original.call(*args, **options, &chunk)
        end

        stored_file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(whole_reads).to eq(0)
        expect(stored_file.reload).to have_attributes(kind: "video", uploader: nil, state: "processing")
        expect(stored_file.opened_upload.read).to eq("video bytes")
      end
    end

    describe "a legacy recording" do
      def legacy_recording = blob_from_before("recording bytes", filename: "minutes.mp3", content_type: "audio/mpeg")

      def media_available(answer) = allow(StoredFile::MediaTools).to receive(:available?).and_return(answer)

      def analyzer_calls
        calls = []
        spy = Class.new(ActiveStorage::Analyzer) do
          define_singleton_method(:accept?) { |_blob| true }
          define_method(:metadata) { calls << blob.id && {} }
        end
        allow(ActiveStorage).to receive(:analyzers).and_return([ spy ])
        calls
      end

      it "waits as a blob, making no file and enqueuing no job, while the media tools are unavailable" do
        media_available(false)
        blob = legacy_recording
        resource = resource_embedding(blob)
        clear_enqueued_jobs

        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }.to raise_error(StoredFile::Rehoming::NotRehomable)

        expect(resource.resourceable.stored_files).to be_empty
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "is re-homed by a later pass once the media tools are available" do
        media_available(false)
        blob = legacy_recording
        resource = resource_embedding(blob)
        expect { StoredFile.rehome_blob!(blob, holder: resource.resourceable) }.to raise_error(StoredFile::Rehoming::NotRehomable)
        media_available(true)

        stored_file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(stored_file.reload).to have_attributes(kind: "audio", state: "processing")
        expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision)
      end

      %w[media_cell_off media_tool_missing].each do |failure|
        it "retries a file that failed as #{failure} once the media tools are available, spending one of its retries" do
          media_available(true)
          blob = legacy_recording
          resource = resource_embedding(blob)
          failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
          failed.update!(state: "failed", failure:, details: failed.details.merge("rehoming_retries" => 2, "rehoming_retried_at" => Time.current.iso8601))
          failed.upload.purge
          clear_enqueued_jobs

          retried = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

          expect([ retried.id, retried.state, retried.details["rehoming_retries"] ]).to eq([ failed.id, "processing", 3 ])
          expect(retried.opened_upload.read).to eq("recording bytes")
          expect(StoredFile::ProcessJob).to have_been_enqueued.with(retried, retried.revision)
        end

        it "leaves a file that failed as #{failure} alone while the media tools are still unavailable" do
          media_available(true)
          blob = legacy_recording
          resource = resource_embedding(blob)
          failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
          failed.update!(state: "failed", failure:, details: failed.details.merge("rehoming_retries" => 1, "rehoming_retried_at" => 2.days.ago.iso8601))
          media_available(false)
          clear_enqueued_jobs

          again = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

          expect([ again.id, again.state, again.details["rehoming_retries"] ]).to eq([ failed.id, "failed", 1 ])
          expect(StoredFile::ProcessJob).not_to have_been_enqueued
        end
      end

      it "stops retrying a file that keeps failing as media_tool_missing at the limit, however many passes meet it" do
        media_available(true)
        blob = legacy_recording
        resource = resource_embedding(blob)
        file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        6.times do
          file.update!(state: "failed", failure: "media_tool_missing")
          file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        end

        expect(file.details["rehoming_retries"]).to eq(StoredFile::Rehoming::MAX_REHOMING_RETRIES)
        expect([ file.state, file.revision ]).to eq([ "failed", StoredFile::Rehoming::MAX_REHOMING_RETRIES ])
      end

      it "retries again once the last retry has lapsed, and a working cleaner brings the file to ready" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        StoredFile::Rehoming::MAX_REHOMING_RETRIES.times do
          file.update!(state: "failed", failure: "cleaner_unavailable")
          file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        end
        file.update!(state: "failed", failure: "cleaner_unavailable")
        clear_enqueued_jobs
        expect(StoredFile.rehome_blob!(blob, holder: resource.resourceable).state).to eq("failed")
        expect(StoredFile::ProcessJob).not_to have_been_enqueued

        travel_to((StoredFile::Rehoming::RETRIES_LAPSE_AFTER + 1.hour).from_now) do
          retried = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
          retried.process(retried.revision)

          expect(retried.details["rehoming_retries"]).to eq(1)
          expect(retried.reload.state).to eq("ready")
        end
      end

      it "lets a job that runs daily retry every day, though the last retry came half an hour into the previous run" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        file.update!(state: "failed", failure: "cleaner_unavailable", details: file.details.merge("rehoming_retries" => 3, "rehoming_retried_at" => 30.minutes.from_now.iso8601))

        travel_to(1.day.from_now) do
          retried = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

          expect([ retried.state, retried.details["rehoming_retries"] ]).to eq([ "processing", 1 ])
        end
      end

      it "counts a failed file with retries recorded and no time as lapsed" do
        blob = blob_from_before
        resource = resource_embedding(blob)
        file = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        file.update!(state: "failed", failure: "stuck", details: file.details.merge("rehoming_retries" => 3))

        retried = StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect([ retried.state, retried.details["rehoming_retries"] ]).to eq([ "processing", 1 ])
      end

      it "runs no Active Storage analyzer when it makes the file" do
        media_available(true)
        blob = legacy_recording
        resource = resource_embedding(blob)
        calls = analyzer_calls

        StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(calls).to be_empty
      end

      it "runs no Active Storage analyzer when it retries the file" do
        media_available(true)
        blob = legacy_recording
        resource = resource_embedding(blob)
        failed = StoredFile.rehome_blob!(blob, holder: resource.resourceable)
        failed.update!(state: "failed", failure: "media_cell_off")
        calls = analyzer_calls

        StoredFile.rehome_blob!(blob, holder: resource.resourceable)

        expect(calls).to be_empty
      end

      it "would run the analyzer for an upload that does not say it is analyzed, so the two checks above can fail" do
        calls = analyzer_calls

        hold_raw_upload_from_before(create(:stored_file, kind: "audio", state: "processing"), "recording bytes", declared: "audio/mpeg")

        expect(calls).not_to be_empty
      end
    end

    describe ".legacy_blob" do
      def node_with(sgid: nil, url: nil)
        attributes = { "sgid" => sgid, "url" => url, "content-type" => "image/jpeg" }.compact.map { |name, value| %(#{name}="#{value}") }.join(" ")
        ActionText::Fragment.wrap("<action-text-attachment #{attributes}></action-text-attachment>").find_all("action-text-attachment").sole
      end

      it "finds the blob a node's sgid names, before its url" do
        named = blob_from_before
        elsewhere = blob_from_before

        found = StoredFile.legacy_blob(node_with(sgid: named.attachable_sgid, url: Rails.application.routes.url_helpers.rails_blob_path(elsewhere, only_path: true)))

        expect(found).to eq(named)
      end

      it "finds the blob by the raw blob address it was uploaded with, when no sgid names one" do
        blob = blob_from_before

        found = StoredFile.legacy_blob(node_with(url: Rails.application.routes.url_helpers.rails_blob_url(blob, host: "app.example.com")))

        expect(found).to eq(blob)
      end

      it "finds the blob by the stripping representation address the editor saves, when no sgid names one" do
        blob = blob_from_before

        found = StoredFile.legacy_blob(node_with(sgid: "not-a-signed-id", url: RichTextImage.path(blob, [ 1024, 768 ])))

        expect(found).to eq(blob)
      end

      it "finds nothing for a stored file's node, whatever its url says" do
        stored_file = create(:stored_file)

        found = StoredFile.legacy_blob(node_with(sgid: stored_file.attachable_sgid, url: RichTextImage.path(blob_from_before, [ 1024, 768 ])))

        expect(found).to be_nil
      end

      it "finds the blob by its address when the sgid names a record that no longer exists" do
        gone = create(:stored_file)
        sgid = gone.attachable_sgid
        gone.destroy!
        blob = blob_from_before

        found = StoredFile.legacy_blob(node_with(sgid:, url: RichTextImage.path(blob, [ 1024, 768 ])))

        expect(found).to eq(blob)
      end

      it "finds nothing for an address that is not a blob's" do
        found = StoredFile.legacy_blob(node_with(url: "/files/preview"))

        expect(found).to be_nil
      end

      it "finds nothing for a blob route whose signed id names no blob" do
        found = StoredFile.legacy_blob(node_with(url: "/rails/active_storage/blobs/redirect/not a signed id/chart.jpg"))

        expect(found).to be_nil
      end
    end

    describe ".legacy_rows_remaining" do
      it "counts each document body that still names an image or a PDF blob, once" do
        pdf = blob_from_before(fixture_bytes("sample.pdf"), filename: "report.pdf", content_type: "application/pdf")
        create(:document, body: body_naming(blob_from_before, pdf))
        create(:document, body: body_naming(blob_from_before))
        create(:document, body: "No files at all")

        remaining = StoredFile.legacy_rows_remaining

        expect(remaining).to eq(2)
      end

      it "stops counting a document once its node names a stored file instead" do
        document = create(:document, body: body_naming(blob_from_before))
        counted_before = StoredFile.legacy_rows_remaining
        document.update!(body: body_naming(create(:stored_file, holder: document)))

        remaining = StoredFile.legacy_rows_remaining

        expect(counted_before).to eq(1)

        expect(remaining).to eq(0)
      end

      it "counts only the field a model writes files into, and no text of a model that writes none" do
        ActionText::RichText.create!(record: create(:project), name: "body", body: body_naming(blob_from_before))
        ActionText::RichText.create!(record: create(:document), name: "summary", body: body_naming(blob_from_before))

        remaining = StoredFile.legacy_rows_remaining

        expect(remaining).to eq(0)
      end

      it "skips a row nothing can re-home, whatever its type names, and still counts the rest" do
        stub_const("Unnamed", Class.new(ApplicationRecord) { self.table_name = "documents" and include(WritesRichTextFiles) })
        stub_const("Tableless", Class.new(ApplicationRecord) { self.table_name = "dropped" and include(WritesRichTextFiles) and has_rich_text(:body) and writes_rich_text_files(:body) })
        stub_const("Undeclared", Class.new(ApplicationRecord) { self.table_name = "documents" and include(WritesRichTextFiles) and writes_rich_text_files(:body) })
        counted, *rest = Array.new(9) { create(:document, body: body_naming(blob_from_before)) }
        types = [ "RenamedSince", "not a class", "", "WritesRichTextFiles", "StoredFile::Details", "Unnamed", "Undeclared", "Tableless" ]
        rest.zip(types) { |document, record_type| ActionText::RichText.where(id: document.body.id).update_all(record_type:) }

        bodies = StoredFile.legacy_bodies

        expect(bodies).to eq([ counted.body ])
      end

      it "does not count the text of a record that is gone" do
        document = create(:document, body: body_naming(blob_from_before))
        document.delete

        remaining = StoredFile.legacy_rows_remaining

        expect(remaining).to eq(0)
      end

      it "does not count a body naming only a blob that is never re-homed" do
        create(:document, body: body_naming(blob_from_before("notes", filename: "notes.txt", content_type: "text/plain")))

        remaining = StoredFile.legacy_rows_remaining

        expect(remaining).to eq(0)
      end
    end
  end
end
