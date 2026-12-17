require "rails_helper"

RSpec.describe Document do
  include ActiveJob::TestHelper
  include StoredFileFixtures
  include QpdfHelpers

  def document_in(project) = create(:resource, project:).resourceable

  def waiting_upload(uploader:, workspace:)
    create(:stored_file, uploader:, workspace:).seal_upload!(StringIO.new(fixture_bytes("gps.jpg")))
  end

  # The node as Lexxy posts it, with the editor's own url, filename, size and dimensions.
  def figure(sgid, alt: "A bar chart", caption: "Sales by quarter")
    %(<action-text-attachment sgid="#{sgid}" content-type="image/jpeg" url="/files/preview" filename="chart.jpg" filesize="2048" width="800" height="600" alt="#{alt}" caption="#{caption}"></action-text-attachment>)
  end

  def legacy_blob_upload = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "chart.jpg", content_type: "image/jpeg")

  def legacy_body_in(project, *blobs)
    html = "<p>Quarterly notes</p>#{blobs.map { |blob| ActionText::Attachment.from_attachable(blob).to_html }.join}"
    [ document_in(project).tap { |document| document.update!(body: html) }, html ]
  end

  describe "#write" do
    it "claims the writer's own unclaimed file" do
      project = create(:project)
      document = document_in(project)
      upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)

      document.write(figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)

      expect(upload.reload).to have_attributes(holder: document, state: "processing")
      expect(StoredFile::ProcessJob).to have_been_enqueued.with(upload, upload.revision)
    end

    it "stores a claimed node without its url, filename or filesize, keeping its alt text and caption" do
      project = create(:project)
      document = document_in(project)
      upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)

      document.write(figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)

      expect(stored_nodes(document).sole.to_h).to eq(
        "sgid" => upload.attachable_sgid, "content-type" => "image/jpeg", "width" => "800", "height" => "600", "alt" => "A bar chart", "caption" => "Sales by quarter"
      )
    end

    it "decides on a file that malformed writing names only on a later read" do
      project = create(:project)
      documents = [ document_in(project), document_in(project) ]
      elsewhere = ready_stored_file(uploader: create(:user), workspace: create(:workspace), holder: document_in(create(:project)))
      second_read = "<form><math><mtext></form><form><mglyph><style></math>"
      fourth_read = "<form><mglyph><tr><form><mtext></form></style></math><form><math><mtext></math></form><math><mtext></form><form><math></math></form><form><mglyph><td><caption><style></mglyph></math>"

      documents.zip([ second_read, fourth_read ]) { |document, opening| document.write(opening + figure(elsewhere.attachable_sgid), by: project.created_by, workspace: project.workspace) }

      expect(documents.map { it.errors.details[:body] }).to all(eq([ { error: :file_from_another_workspace } ]))
      expect(documents.map { it.reload.body.to_s }.join).not_to include(elsewhere.attachable_sgid)
    end

    it "stores writing that reads back as it was stored" do
      project = create(:project)
      document = document_in(project)

      document.write("<form><math><mtext></form><form><mglyph><style></math><b>one</b></style></form><pre>\n\n\n\nputs 1</pre>", by: project.created_by, workspace: project.workspace)

      stored = document.reload.body.body.to_html
      expect(stored).to include("puts 1")
      expect(ActionText::Content.new(stored).to_html).to eq(stored)
    end

    it "refuses writing that still changes after every read allowed" do
      project = create(:project)
      document = document_in(project)
      stub_const("SettledRichText::READS", 1)

      document.write("<p>Open <b>bold<div>words", by: project.created_by, workspace: project.workspace)

      expect(document.errors.details[:body]).to eq([ { error: :unreadable } ])
    end

    it "draws text that can't be read again as its words alone" do
      stub_const("SettledRichText::READS", 1)

      expect(Document.new.without_pasted("<p>Open <b>bold<div>words")).to eq("<p>Open bold\n\nwords</p>")
    end

    it "refuses when a file's original is removed between deciding and copying" do
      project = create(:project)
      document = document_in(project)
      allow(document).to receive(:copies_by_source).and_raise(StoredFile::Holding::OriginalRemoved)

      document.write("<p>Text</p>", by: project.created_by, workspace: project.workspace)

      expect(document.errors.details[:body]).to eq([ { error: :file_not_ready } ])
    end

    it "saves malformed writing that names the same files each time it is read" do
      project = create(:project)
      document = document_in(project)
      upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)

      document.write("<p>Open <b>bold<div>#{figure(upload.attachable_sgid)}</p><pre>\n\n\n\n\nputs 1</pre>", by: project.created_by, workspace: project.workspace)

      expect(document.errors).to be_empty
      expect(upload.reload.holder).to eq(document)
    end

    it "drops an attachment that carries its own HTML and names no record" do
      project = create(:project)
      document = document_in(project)

      document.write(%(<p>Text</p><action-text-attachment content-type="text/html" content="<b>own</b>"></action-text-attachment>), by: project.created_by, workspace: project.workspace)

      expect(document.reload.body.body.to_html).to eq("<p>Text</p>")
    end

    it "stores a claimed node without HTML the browser put in it" do
      project = create(:project)
      document = document_in(project)
      upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)

      document.write(figure(upload.attachable_sgid).sub("alt=", %(content="<b>own</b>" alt=)), by: project.created_by, workspace: project.workspace)

      expect(stored_nodes(document).sole.to_h).not_to have_key("content")
    end

    it "claims for a document this write saves for the first time" do
      project = create(:project)
      document = Document.new
      upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)

      document.write(figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)

      expect(document).to be_persisted
      expect(upload.reload.holder).to eq(document)
    end

    it "keeps a file this document already holds, without claiming it again" do
      project = create(:project)
      document = document_in(project)
      held = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: document)

      document.write(figure(held.attachable_sgid), by: project.created_by, workspace: project.workspace)

      expect(document.stored_files).to eq([ held ])
      expect(held.reload).to have_attributes(holder: document, state: "ready")
      expect(StoredFile::ProcessJob).not_to have_been_enqueued
      expect(stored_nodes(document).sole["sgid"]).to eq(held.attachable_sgid)
    end

    it "copies a file another document holds when the writer may see it, and the node names the copy" do
      project = create(:project)
      document = document_in(project)
      source = ready_stored_file(uploader: create(:user), workspace: project.workspace, holder: document_in(project))

      document.write(figure(source.attachable_sgid), by: project.created_by, workspace: project.workspace)

      copy = document.stored_files.sole
      expect(copy.id).not_to eq(source.id)
      expect(copy).to have_attributes(uploader: source.uploader, workspace: project.workspace, state: "processing")
      expect(source.reload.holder).not_to eq(document)
      expect(stored_nodes(document).sole.to_h).to eq(
        "sgid" => copy.attachable_sgid, "content-type" => "image/jpeg", "width" => "800", "height" => "600", "alt" => "A bar chart", "caption" => "Sales by quarter"
      )
    end

    it "drops another writer's unclaimed file, saving the rest without its node" do
      project = create(:project)
      document = document_in(project)
      theirs = waiting_upload(uploader: create(:user), workspace: project.workspace)

      document.write("<p>Our results</p>#{figure(theirs.attachable_sgid)}", by: project.created_by, workspace: project.workspace)

      expect(stored_nodes(document)).to be_empty
      expect(document.body.to_plain_text).to eq("Our results")
      expect(theirs.reload).to have_attributes(holder: nil, state: "waiting")
    end

    it "claims the writer's own waiting PDF as it claims an image, storing its node without url, filename or filesize" do
      project = create(:project)
      document = document_in(project)
      upload = create(:stored_file, kind: "pdf", uploader: project.created_by, workspace: project.workspace)
      upload.seal_upload!(StringIO.new("%PDF-1.7\n"))
      node = %(<action-text-attachment sgid="#{upload.attachable_sgid}" content-type="application/pdf" url="/files/preview" filename="minutes.pdf" filesize="2048" caption="Minutes"></action-text-attachment>)

      document.write(node, by: project.created_by, workspace: project.workspace)

      expect(upload.reload).to have_attributes(holder: document, state: "processing")
      expect(StoredFile::ProcessJob).to have_been_enqueued.with(upload, upload.revision)
      expect(stored_nodes(document).sole.to_h).to eq("sgid" => upload.attachable_sgid, "content-type" => "application/pdf", "caption" => "Minutes")
    end

    it "copies a ready PDF another document holds, as it copies an image" do
      project = create(:project)
      document = document_in(project)
      source = create(:stored_file, kind: "pdf", workspace: project.workspace, holder: document_in(project))
      source.seal_upload!(StringIO.new(sample_pdf))
      source.process(source.begin_processing!)
      node = %(<action-text-attachment sgid="#{source.attachable_sgid}" content-type="application/pdf"></action-text-attachment>)

      document.write(node, by: project.created_by, workspace: project.workspace)

      copy = document.stored_files.sole
      expect(copy).to have_attributes(kind: "pdf", state: "processing", original_content_type: "application/pdf")
      expect(stored_nodes(document).sole["sgid"]).to eq(copy.attachable_sgid)
    end

    it "re-homes the image and PDF blobs its saved body embeds, leaving their nodes exactly as they are while the files process" do
      project = create(:project)
      document = document_in(project)
      image = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "chart.jpg", content_type: "image/jpeg")
      pdf = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF-1.4"), filename: "report.pdf", content_type: "application/pdf")
      nodes = [ image, pdf ].map { |blob| ActionText::Attachment.from_attachable(blob, caption: "From before", url: "/legacy", filename: blob.filename.to_s) }
      document.update!(body: nodes.map(&:to_html).join)

      document.write(nodes.map(&:to_html).join, by: project.created_by, workspace: project.workspace)

      expect(stored_nodes(document).map(&:to_h)).to eq(nodes.map { |node| node.node.to_h })
      expect(document.stored_files.pluck(:kind, :state)).to contain_exactly([ "image", "processing" ], [ "pdf", "processing" ])
    end

    it "claims, copies and releases nothing, and enqueues no job, when a copy fails part way through the write" do
      project = create(:project)
      document = document_in(project)
      gone = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: document)
      upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)
      copyable = ready_stored_file(workspace: project.workspace, holder: document_in(project))
      not_ready = ready_stored_file(workspace: project.workspace, holder: document_in(project))
      not_ready.update_column(:state, "processing")
      html = [ upload, copyable, not_ready ].map { |stored_file| figure(stored_file.attachable_sgid) }.join
      clear_enqueued_jobs

      document.write(html, by: project.created_by, workspace: project.workspace)

      expect(document.errors.details[:body]).to include({ error: :file_not_ready })
      expect(upload.reload).to have_attributes(holder: nil, state: "waiting")
      expect(document.stored_files.reload).to eq([ gone ])
      expect(document.reload.body.to_plain_text).to eq("Default content")
      expect(StoredFile::ProcessJob).not_to have_been_enqueued
      expect(ActiveStorage::PurgeJob).not_to have_been_enqueued
    end

    it "keeps the file the old body names, and the old body, when a copy fails inside a caller's own transaction" do
      project = create(:project)
      document = document_in(project)
      named = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: document)
      document.update!(body: figure(named.attachable_sgid))
      copyable = ready_stored_file(workspace: project.workspace, holder: document_in(project))
      not_ready = ready_stored_file(workspace: project.workspace, holder: document_in(project))
      not_ready.update_column(:state, "processing")
      html = [ copyable, not_ready ].map { |stored_file| figure(stored_file.attachable_sgid) }.join

      ActiveRecord::Base.transaction { document.write(html, by: project.created_by, workspace: project.workspace) }

      expect(document.errors.details[:body]).to include({ error: :file_not_ready })
      expect(StoredFile).to exist(named.id)
      expect(stored_nodes(document.reload).map { |node| node["sgid"] }).to eq([ named.attachable_sgid ])
    end

    it "reads no file's bytes to claim or keep" do
      project = create(:project)
      document = document_in(project)
      held = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: document)
      upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)
      allow(ActiveStorage::Blob.service).to receive(:download).and_call_original
      allow(ActiveStorage::Blob.service).to receive(:download_chunk).and_call_original

      document.write(figure(held.attachable_sgid) + figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)

      expect(ActiveStorage::Blob.service).not_to have_received(:download)
      expect(ActiveStorage::Blob.service).not_to have_received(:download_chunk)
    end

    describe "releasing" do
      it "releases a file this document held that no node names any more" do
        project = create(:project)
        document = document_in(project)
        kept = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: document)
        gone = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: document)

        document.write(figure(kept.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(StoredFile).not_to exist(gone.id)
        expect(document.stored_files).to eq([ kept ])
      end

      it "keeps a file while any node still names it, when one of two nodes naming it goes" do
        project = create(:project)
        document = document_in(project)
        twice = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: document)
        document.update!(body: figure(twice.attachable_sgid) + figure(twice.attachable_sgid))

        document.write(figure(twice.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(twice.reload.holder).to eq(document)
      end

      it "releases its own copy and leaves the file another document holds untouched" do
        project = create(:project)
        document = document_in(project)
        other = document_in(project)
        source = ready_stored_file(workspace: project.workspace, holder: other)
        copy = source.copy_for(holder: document, workspace: project.workspace, by: create(:user))

        document.write("<p>No figure</p>", by: project.created_by, workspace: project.workspace)

        expect(StoredFile).not_to exist(copy.id)
        expect(source.reload).to have_attributes(holder: other, state: "ready")
      end
    end

    it "drops a node naming a stored file that no longer exists" do
      project = create(:project)
      document = document_in(project)
      released = waiting_upload(uploader: project.created_by, workspace: project.workspace)
      released.release!

      document.write("<p>Our results</p>#{figure(released.attachable_sgid)}", by: project.created_by, workspace: project.workspace)

      expect(stored_nodes(document)).to be_empty
      expect(document.body.to_plain_text).to eq("Our results")
    end

    describe "copying at most twenty files in one save" do
      # Ready with a sealed original, without running the job, so a save has many files to copy cheaply.
      def copyable_files(count, project:)
        holder = document_in(project)
        Array.new(count) do
          stored_file = create(:stored_file, uploader: project.created_by, workspace: project.workspace, holder:, state: "ready", original_content_type: "image/jpeg")
          stored_file.original.attach(io: StringIO.new(StoredFile::Original.encrypt(fixture_bytes("gps.jpg"), stored_file_id: stored_file.id)), **StoredFile::Original::STORED_AS)
          stored_file
        end
      end

      it "copies twenty files other documents hold, enqueuing a job for each" do
        project = create(:project)
        document = document_in(project)
        html = copyable_files(20, project:).map { |stored_file| figure(stored_file.attachable_sgid) }.join

        document.write(html, by: project.created_by, workspace: project.workspace)

        expect(document.errors).to be_empty
        expect(document.stored_files.count).to eq(20)
        expect(StoredFile::ProcessJob).to have_been_enqueued.exactly(20).times
      end

      it "refuses a save that would copy twenty-one, copying, enqueuing and saving nothing" do
        project = create(:project)
        document = document_in(project)
        html = copyable_files(21, project:).map { |stored_file| figure(stored_file.attachable_sgid) }.join

        document.write(html, by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to eq([ { error: :too_many_copies, count: 20 } ])
        expect(document.errors.messages_for(:body)).to eq([ I18n.t("activerecord.errors.models.document.attributes.body.too_many_copies", count: 20) ])
        expect(document.stored_files).to be_empty
        expect(document.reload.body.to_plain_text).to eq("Default content")
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "counts only new copies, never the copies the document already holds" do
        project = create(:project)
        document = document_in(project)
        held = copyable_files(1, project:).sole.copy_for(holder: document, workspace: project.workspace, by: create(:user))
        clear_enqueued_jobs
        html = ([ held ] + copyable_files(20, project:)).map { |stored_file| figure(stored_file.attachable_sgid) }.join

        document.write(html, by: project.created_by, workspace: project.workspace)

        expect(document.errors).to be_empty
        expect(document.stored_files.count).to eq(21)
        expect(StoredFile::ProcessJob).to have_been_enqueued.exactly(20).times
      end
    end

    describe "copying a video" do
      def copyable_video(project:)
        video = create(:stored_file, kind: "video", uploader: create(:user), workspace: project.workspace, holder: document_in(project), state: "ready",
                                     original_content_type: "video/mp4")
        video.original.attach(io: StringIO.new(StoredFile::Original.encrypt("video bytes", stored_file_id: video.id)), **StoredFile::Original::STORED_AS)
        video
      end

      def videos_waiting(user, count) = count.times { create(:stored_file, kind: "video", uploader: user, state: "processing") }

      it "names the writer as the one who made each copy, keeping the source's uploader" do
        project = create(:project)
        document = document_in(project)
        source = copyable_video(project:)

        document.write(figure(source.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(document.stored_files.sole).to have_attributes(copied_by: project.created_by, uploader: source.uploader, kind: "video")
      end

      it "refuses a writer with the limit of videos waiting another pasted video, copying, enqueuing and saving nothing" do
        project = create(:project)
        document = document_in(project)
        videos_waiting(project.created_by, StoredFile::VIDEOS_WAITING_LIMIT)
        html = figure(copyable_video(project:).attachable_sgid)

        document.write(html, by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to eq([ { error: :videos_waiting, count: StoredFile::VIDEOS_WAITING_LIMIT } ])
        expect(document.errors.messages_for(:body)).to eq([ I18n.t("activerecord.errors.models.document.attributes.body.videos_waiting", count: StoredFile::VIDEOS_WAITING_LIMIT) ])
        expect(document.stored_files).to be_empty
        expect(document.reload.body.to_plain_text).to eq("Default content")
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "counts each video copy it makes in one save, refusing the one past the limit" do
        project = create(:project)
        document = document_in(project)
        html = Array.new(StoredFile::VIDEOS_WAITING_LIMIT + 1) { figure(copyable_video(project:).attachable_sgid) }.join

        document.write(html, by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to eq([ { error: :videos_waiting, count: StoredFile::VIDEOS_WAITING_LIMIT } ])
        expect(document.stored_files).to be_empty
      end

      it "still raises a copy refused for any other reason, never answering it as the video cap" do
        project = create(:project)
        document = document_in(project)
        html = figure(copyable_video(project:).attachable_sgid)
        refused = StoredFile.new.tap { it.errors.add(:kind, :inclusion) }
        allow(StoredFile).to receive(:create!).and_raise(ActiveRecord::RecordInvalid.new(refused))

        expect { document.write(html, by: project.created_by, workspace: project.workspace) }.to raise_error(ActiveRecord::RecordInvalid)
      end

      it "still raises the document's own refusal to save" do
        project = create(:project)
        document = document_in(project)
        allow(document).to receive(:save!).and_raise(ActiveRecord::RecordInvalid.new(document))

        expect { document.write(figure(copyable_video(project:).attachable_sgid), by: project.created_by, workspace: project.workspace) }
          .to raise_error(ActiveRecord::RecordInvalid)
      end

      it "gives the writer's new-file budget back when it refuses the copies" do
        project = create(:project)
        document = document_in(project)
        videos_waiting(project.created_by, StoredFile::VIDEOS_WAITING_LIMIT)
        allow(StoredFile::NewFileBudget).to receive(:give_back).and_call_original

        document.write(figure(copyable_video(project:).attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(StoredFile::NewFileBudget).to have_received(:give_back).with(project.created_by, 1)
      end
    end

    describe "refusing" do
      def body_message(key) = I18n.t("activerecord.errors.models.document.attributes.body.#{key}")

      it "refuses a file from another workspace, saving, claiming and copying nothing" do
        project = create(:project)
        document = document_in(project)
        upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)
        elsewhere = ready_stored_file(uploader: project.created_by, workspace: create(:workspace), holder: create(:document))

        document.write(figure(upload.attachable_sgid) + figure(elsewhere.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to include({ error: :file_from_another_workspace })
        expect(document.errors.messages_for(:body)).to eq([ body_message(:file_from_another_workspace) ])
        expect(document.reload.body.to_plain_text).to eq("Default content")
        expect(upload.reload).to have_attributes(holder: nil, state: "waiting")
        expect(document.stored_files).to be_empty
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "refuses a file the writer may not see, saving, claiming and copying nothing" do
        project = create(:project)
        document = document_in(project)
        upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)
        unseen = ready_stored_file(workspace: project.workspace, holder: document_in(create(:project, workspace: project.workspace)))

        document.write(figure(upload.attachable_sgid) + figure(unseen.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to include({ error: :file_not_visible })
        expect(document.errors.messages_for(:body)).to eq([ body_message(:file_not_visible) ])
        expect(document.reload.body.to_plain_text).to eq("Default content")
        expect(upload.reload).to have_attributes(holder: nil, state: "waiting")
        expect(document.stored_files).to be_empty
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "says a file the writer can't see isn't visible, never that its original was removed" do
        project = create(:project)
        document = document_in(project)
        unseen = ready_stored_file(workspace: project.workspace, holder: document_in(create(:project, workspace: project.workspace)))
        unseen.remove_original!

        document.write(figure(unseen.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to eq([ { error: :file_not_visible } ])
      end

      it "refuses an upload another save claims first, claiming, copying and releasing nothing" do
        project = create(:project)
        document = document_in(project)
        rival = document_in(project)
        gone = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: document)
        upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)
        clear_enqueued_jobs
        raced = false
        allow(StoredFile).to receive(:where).and_wrap_original do |where, *args, **options|
          where.call(*args, **options).load.tap do
            upload.update_columns(holder_type: "Document", holder_id: rival.id, state: "processing") unless raced
            raced = true
          end
        end

        document.write(figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to include({ error: :file_changed })
        expect(document.errors.messages_for(:body)).to eq([ body_message(:file_changed) ])
        expect(document.reload.body.to_plain_text).to eq("Default content")
        expect(upload.reload.holder).to eq(rival)
        expect(document.stored_files).to eq([ gone ])
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "refuses a file held by anything but a document, such as the workspace's logo, copying nothing" do
        project = create(:project)
        document = document_in(project)
        logo = ready_stored_file(workspace: project.workspace, holder: project.workspace)

        document.write(figure(logo.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to include({ error: :file_not_copyable })
        expect(document.reload.body.to_plain_text).to eq("Default content")
        expect(document.stored_files).to be_empty
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "refuses a file another document holds whose original was removed, ready or being cleaned again, saving and copying nothing" do
        project = create(:project)
        document = document_in(project)
        ready, cleaning = Array.new(2) { ready_stored_file(workspace: project.workspace, holder: document_in(project), uploader: project.created_by) }
        cleaning.reprocess!(by: project.created_by)
        [ ready, cleaning ].each(&:remove_original!)
        clear_enqueued_jobs

        refused = [ [ ready ], [ cleaning ], [ ready, cleaning ] ].map do |removed|
          Document.find(document.id).write(removed.map { figure(it.attachable_sgid) }.join, by: project.created_by, workspace: project.workspace)
        end

        expect(refused.map { it.errors.details[:body] }).to all(eq([ { error: :file_original_removed } ]))
        expect(refused.first.errors.messages_for(:body)).to eq([ "A file you added can no longer be copied. Remove it, or upload it yourself, then save again." ])
        expect(document.reload.body.to_plain_text).to eq("Default content")
        expect(document.stored_files).to be_empty
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "keeps a figure the document holds itself after its original is removed" do
        project = create(:project)
        document = document_in(project)
        held = ready_stored_file(workspace: project.workspace, holder: document, uploader: project.created_by)
        document.update!(body: figure(held.attachable_sgid))
        held.remove_original!

        document.write(figure(held.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(document.errors).to be_empty
        expect(document.stored_files.reload).to eq([ held ])
      end

      it "refuses a file another document holds that is not ready to copy, saving and copying nothing" do
        project = create(:project)
        document = document_in(project)
        processing = ready_stored_file(workspace: project.workspace, holder: document_in(project))
        processing.update_column(:state, "processing")

        document.write(figure(processing.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to include({ error: :file_not_ready })
        expect(document.errors.messages_for(:body)).to eq([ body_message(:file_not_ready) ])
        expect(document.reload.body.to_plain_text).to eq("Default content")
        expect(document.stored_files).to be_empty
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      {
        "three slashes after its scheme" => ->(path) { "https:///app.example.com#{path}" },
        "four mixed slashes after its scheme" => ->(path) { "http:/\\//app.example.com#{path}" },
        "a leading control character" => ->(path) { "\x01#{path}" },
        "leading control characters and a space" => ->(path) { "\x1f\x01 #{path}" }
      }.each do |spelling, address|
        it "refuses another workspace's blob whose address is spelled with #{spelling}" do
          project = create(:project)
          document = document_in(project)
          blob = legacy_blob_upload
          legacy_body_in(create(:project), blob)
          node = %(<action-text-attachment content-type="image/jpeg" url="#{address.call(RichTextImage.path(blob, [ 1024, 768 ]))}"></action-text-attachment>)

          document.write("<p>Typed words</p>#{node}", by: project.created_by, workspace: project.workspace)

          expect(document.errors.details[:body]).to eq([ { error: :file_pasted } ])
        end

        it "re-homes the document's own blob whose address is spelled with #{spelling}" do
          project = create(:project)
          blob = legacy_blob_upload
          document, = legacy_body_in(project, blob)
          node = %(<action-text-attachment content-type="image/jpeg" url="#{address.call(RichTextImage.path(blob, [ 1024, 768 ]))}"></action-text-attachment>)

          written = Document.find(document.id).write(node, by: project.created_by, workspace: project.workspace)

          aggregate_failures do
            expect(written.errors).to be_empty
            expect(document.stored_files.sole.details["rehomed_from_blob_id"]).to eq(blob.id)
            expect(stored_nodes(document).map { |stored| stored["sgid"] }).to eq([ blob.attachable_sgid ])
          end
        end
      end

      it "saves an image whose address is no route of the app as the remote image it is" do
        project = create(:project)
        document = document_in(project)
        remote = %(<action-text-attachment content-type="image/jpeg" url="/nowhere/chart.jpg"></action-text-attachment>)

        written = document.write("<p>Typed words</p>#{remote}", by: project.created_by, workspace: project.workspace)

        expect(written.errors).to be_empty
        expect(stored_nodes(document).sole["url"]).to eq("/nowhere/chart.jpg")
      end

      it "refuses a blob pasted from another document in the workspace, saving and re-homing nothing" do
        project = create(:project)
        document = document_in(project)
        _, pasted = legacy_body_in(create(:project, workspace: project.workspace), legacy_blob_upload)

        document.write(pasted, by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to eq([ { error: :file_pasted } ])
        expect(document.errors.messages_for(:body)).to eq([ body_message(:file_pasted) ])
        expect(document.reload.body.to_plain_text).to eq("Default content")
        expect(StoredFile.count).to eq(0)
      end

      it "refuses a blob pasted from another workspace's document, saving and re-homing nothing" do
        project = create(:project)
        document = document_in(project)
        _, pasted = legacy_body_in(create(:project), legacy_blob_upload)

        document.write(pasted, by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to eq([ { error: :file_pasted } ])
        expect(document.reload.body.to_plain_text).to eq("Default content")
        expect(StoredFile.count).to eq(0)
      end

      it "refuses every blob for a document this write would save for the first time" do
        project = create(:project)
        document = Document.new
        _, pasted = legacy_body_in(project, legacy_blob_upload)

        document.write(pasted, by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to eq([ { error: :file_pasted } ])
        expect(document).to be_new_record
      end

      it "refuses a blob named only by its address, which would draw it as a remote image" do
        project = create(:project)
        document = document_in(project)
        blob = legacy_blob_upload
        addressed = %(<action-text-attachment content-type="image/jpeg" url="#{RichTextImage.path(blob, [ 1024, 768 ])}"></action-text-attachment>)

        document.write(addressed, by: project.created_by, workspace: project.workspace)

        expect(document.errors.details[:body]).to eq([ { error: :file_pasted } ])
        expect(document.reload.body.to_plain_text).to eq("Default content")
      end

      {
        "the representation route without redirect" => ->(path) { path.sub("/representations/redirect/", "/representations/") },
        "the representation proxy route" => ->(path) { path.sub("/representations/redirect/", "/representations/proxy/") },
        "the blob route without redirect" => ->(path) { path.sub(%r{/representations/redirect/([^/]+)/[^/]+/}, '/blobs/\1/') },
        "the blob proxy route" => ->(path) { path.sub(%r{/representations/redirect/([^/]+)/[^/]+/}, '/blobs/proxy/\1/') },
        "a dot segment" => ->(path) { "/files/..#{path}" },
        "an encoded dot segment" => ->(path) { "/files/%2E%2e#{path}" },
        "a doubled slash" => ->(path) { path.sub("/rails/", "/rails//") },
        "backslashes" => ->(path) { path.tr("/", "\\") },
        "a host and a dot segment" => ->(path) { "https://app.example.com/files/./..#{path}" },
        "a space in its name" => ->(path) { path.sub("file.jpg", "my file.jpg") },
        "a newline and a tab inside it" => ->(path) { path.sub("active_storage", "active_\n\tstorage") },
        "leading whitespace" => ->(path) { "  #{path}" },
        "a query holding dot segments" => ->(path) { "#{path}?back=/../.." }
      }.each do |shape, address|
        it "refuses another workspace's blob named only by its address through #{shape}" do
          project = create(:project)
          document = document_in(project)
          blob = legacy_blob_upload
          legacy_body_in(create(:project), blob)
          node = %(<action-text-attachment content-type="image/jpeg" url="#{address.call(RichTextImage.path(blob, [ 1024, 768 ]))}"></action-text-attachment>)

          document.write("<p>Typed words</p>#{node}", by: project.created_by, workspace: project.workspace)

          expect(document.errors.details[:body]).to eq([ { error: :file_pasted } ])
          expect(document.reload.body.to_plain_text).to eq("Default content")
        end
      end
    end

    describe "a node naming a blob its saved body embeds" do
      it "re-homes the blob onto a file the document holds, leaving the node on its blob while the file processes" do
        project = create(:project)
        blob = legacy_blob_upload
        document, html = legacy_body_in(project, blob)

        written = document.write(html, by: project.created_by, workspace: project.workspace)

        stored_file = document.stored_files.sole
        aggregate_failures do
          expect(written.errors).to be_empty
          expect(stored_file).to have_attributes(state: "processing", uploader: nil, kind: "image")
          expect(stored_file.details["rehomed_from_blob_id"]).to eq(blob.id)
          expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision)
          expect(stored_nodes(document).map { |node| node["sgid"] }).to eq([ blob.attachable_sgid ])
        end
      end

      it "names the re-homed file on the first save after it is ready, making no second file" do
        project = create(:project)
        blob = legacy_blob_upload
        document, html = legacy_body_in(project, blob)
        document.write(html, by: project.created_by, workspace: project.workspace)
        stored_file = document.stored_files.sole
        stored_file.process(stored_file.revision)

        Document.find(document.id).write(html, by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(document.reload.stored_files).to eq([ stored_file ])
          expect(stored_nodes(document).map { |node| [ node["sgid"], node["url"] ] }).to eq([ [ stored_file.reload.attachable_sgid, nil ] ])
        end
      end

      it "names the ready re-homed file from a node naming its blob only by address, so the blob is purged and the file stays" do
        project = create(:project)
        blob = legacy_blob_upload
        document, html = legacy_body_in(project, blob)
        document.write(html, by: project.created_by, workspace: project.workspace)
        stored_file = document.stored_files.sole
        stored_file.process(stored_file.revision)
        addressed = %(<action-text-attachment content-type="image/jpeg" url="#{RichTextImage.path(blob, [ 1024, 768 ])}"></action-text-attachment>)

        Document.find(document.id).write(addressed, by: project.created_by, workspace: project.workspace)
        first_save = stored_nodes(document).map { |node| [ node["sgid"], node["url"] ] }
        perform_enqueued_jobs(only: ActiveStorage::PurgeJob)
        Document.find(document.id).write(document.reload.body.body.to_html, by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(first_save).to eq([ [ stored_file.attachable_sgid, nil ] ])
          expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
          expect(stored_file.reload).to have_attributes(state: "ready", holder: document)
        end
      end

      it "keeps a blob named only by its address embedded while its re-homed file processes, naming it by sgid" do
        project = create(:project)
        blob = legacy_blob_upload
        document, html = legacy_body_in(project, blob)
        document.write(html, by: project.created_by, workspace: project.workspace)
        processing = document.stored_files.sole
        addressed = %(<action-text-attachment content-type="image/jpeg" url="#{RichTextImage.path(blob, [ 1024, 768 ])}"></action-text-attachment>)

        Document.find(document.id).write(addressed, by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(stored_nodes(document).map { |node| node["sgid"] }).to eq([ blob.attachable_sgid ])
          expect(document.body.embeds.blobs).to eq([ blob ])
          expect(processing.reload).to have_attributes(state: "processing", holder: document)
        end
      end

      it "hands the editor the blob's stripping representation while the re-homed file processes, never the file's preview" do
        project = create(:project)
        blob = legacy_blob_upload
        document, html = legacy_body_in(project, blob)

        document.write(html, by: project.created_by, workspace: project.workspace)

        editor = Nokogiri::HTML5.fragment(document.reload.body.to_editor_html).at_css("action-text-attachment")
        expect(editor["url"]).to eq(RichTextImage.path(blob, [ 1024, 768 ]))
      end

      it "keeps a failed re-homed file while the node names its blob, making no new one" do
        project = create(:project)
        blob = legacy_blob_upload
        document, html = legacy_body_in(project, blob)
        document.write(html, by: project.created_by, workspace: project.workspace)
        failed = document.stored_files.sole
        failed.update_column(:state, "failed")
        clear_enqueued_jobs

        Document.find(document.id).write(html, by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(document.reload.stored_files).to eq([ failed ])
          expect(failed.reload.state).to eq("failed")
          expect(StoredFile::ProcessJob).not_to have_been_enqueued
          expect(stored_nodes(document).map { |node| node["sgid"] }).to eq([ blob.attachable_sgid ])
        end
      end

      it "re-homes an embedded SVG blob on save, its file processing and its node still on the blob" do
        project = create(:project)
        svg = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("<svg xmlns='http://www.w3.org/2000/svg'/>"), filename: "mark.svg", content_type: "image/svg+xml")
        document, html = legacy_body_in(project, svg)

        written = document.write(html, by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(written.errors).to be_empty
          expect(document.stored_files.sole.state).to eq("processing")
          expect(stored_nodes(document).map { |node| node["sgid"] }).to eq([ svg.attachable_sgid ])
        end
      end

      it "leaves the node of a blob of a kind re-homing does not take as it was" do
        project = create(:project)
        notes = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("notes"), filename: "notes.txt", content_type: "text/plain")
        document, html = legacy_body_in(project, notes)

        written = document.write(html, by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(written.errors).to be_empty
          expect(document.stored_files).to be_empty
          expect(stored_nodes(document).map { |node| node["sgid"] }).to eq([ notes.attachable_sgid ])
        end
      end

      it "leaves the node of a blob over the upload cap, saving the rest of the body and making no file" do
        project = create(:project)
        oversized = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("\0" * (StoredFiles.largest_size + 1)), filename: "huge.jpg", content_type: "image/jpeg", identify: false)
        document, html = legacy_body_in(project, oversized)

        written = document.write("#{html}<p>Added later</p>", by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(written.errors).to be_empty
          expect(document.reload.body.to_plain_text).to include("Added later")
          expect(StoredFile.count).to eq(0)
          expect(stored_nodes(document).map { |node| node["sgid"] }).to eq([ oversized.attachable_sgid ])
        end
      end

      it "leaves the node of a blob whose bytes are missing from storage, still re-homing the body's other blobs" do
        project = create(:project)
        missing = legacy_blob_upload
        present = legacy_blob_upload
        document, html = legacy_body_in(project, missing, present)
        missing.service.delete(missing.key)

        written = document.write("#{html}<p>Added later</p>", by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(written.errors).to be_empty
          expect(document.reload.body.to_plain_text).to include("Added later")
          expect(document.stored_files.map { |stored_file| stored_file.details["rehomed_from_blob_id"] }).to eq([ present.id ])
          expect(stored_nodes(document).map { |node| node["sgid"] }).to eq([ missing.attachable_sgid, present.attachable_sgid ])
        end
      end
    end

    describe "a form loaded before re-homing" do
      def rehome_until_purged
        StoredFile::RehomeJob.perform_now
        StoredFile.where(state: "processing").find_each { |stored_file| stored_file.process(stored_file.revision) }
        StoredFile::RehomeJob.perform_now
        perform_enqueued_jobs(only: ActiveStorage::PurgeJob)
      end

      it "keeps the file re-homed from a purged blob its stale node names, and saves the node naming that file" do
        project = create(:project)
        blob = legacy_blob_upload
        document, stale = legacy_body_in(project, blob)
        rehome_until_purged
        stored_file = document.stored_files.sole

        written = Document.find(document.id).write(stale, by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
          expect(written.errors).to be_empty
          expect(stored_file.reload).to have_attributes(state: "ready", holder: document)
          expect(stored_file.original).to be_attached
          expect(stored_nodes(document).map { |node| [ node["sgid"], node["url"] ] }).to eq([ [ stored_file.attachable_sgid, nil ] ])
        end
      end

      it "leaves a node on its blob while the file re-homed from it is still processing, as the job does, and keeps that file" do
        project = create(:project)
        blob = legacy_blob_upload
        document, stale = legacy_body_in(project, blob)
        StoredFile::RehomeJob.perform_now
        processing = document.stored_files.sole

        document.write(stale, by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(stored_nodes(document).map { |node| node["sgid"] }).to eq([ blob.attachable_sgid ])
          expect(document.reload.stored_files).to eq([ processing ])
          expect(processing.reload.state).to eq("processing")
        end
      end

      # The new-file budget is spent last before the write takes its lock, so what runs there runs between its read and its lock.
      def once_read_before_the_lock(&block)
        allow(StoredFile::NewFileBudget).to receive(:spend).once.and_wrap_original do |spend, *args|
          block.call
          spend.call(*args)
        end
      end

      it "refuses a save the job and the purge overtake, losing neither text nor file and giving the budget back, and takes the next one" do
        project = create(:project)
        document, posted = legacy_body_in(project, legacy_blob_upload)
        StoredFile::RehomeJob.perform_now
        stored_file = document.stored_files.sole
        pasted = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: document_in(project))
        posted += figure(pasted.attachable_sgid)
        once_read_before_the_lock { rehome_until_purged }
        allow(StoredFile::NewFileBudget).to receive(:give_back).and_call_original

        refused = Document.find(document.id).write("<p>Edited</p>#{posted}", by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(refused.errors.details[:body]).to eq([ { error: :file_changed } ])
          expect(StoredFile::NewFileBudget).to have_received(:give_back).with(project.created_by, 1)
          expect(document.reload.body.to_plain_text).to include("Quarterly notes")
          expect(stored_nodes(document).map { it["sgid"] }).to eq([ stored_file.attachable_sgid ])
          expect(stored_file.reload).to have_attributes(state: "ready", holder: document)
        end

        allow(StoredFile::NewFileBudget).to receive(:spend).and_call_original
        saved = Document.find(document.id).write("<p>Edited</p>#{posted}", by: project.created_by, workspace: project.workspace)

        expect(saved.errors).to be_empty
        expect(document.reload.body.to_plain_text).to include("Edited")
        expect(document.stored_files.count).to eq(2)
        expect(stored_nodes(document).first["sgid"]).to eq(stored_file.attachable_sgid)
      end

      it "keeps the file when the job overtakes a save and the old blob is not purged yet, and once it would be" do
        project = create(:project)
        document, posted = legacy_body_in(project, legacy_blob_upload)
        StoredFile::RehomeJob.perform_now
        stored_file = document.stored_files.sole
        once_read_before_the_lock do
          stored_file.reload.process(stored_file.revision)
          StoredFile::RehomeJob.perform_now
        end

        written = Document.find(document.id).write("<p>Edited</p>#{posted}", by: project.created_by, workspace: project.workspace)
        perform_enqueued_jobs(only: ActiveStorage::PurgeJob)

        aggregate_failures do
          expect(written.errors).to be_empty
          expect(document.reload.body.to_plain_text).to include("Edited")
          expect(stored_file.reload).to have_attributes(state: "ready", holder: document)
          expect(stored_nodes(document).sole["sgid"]).to satisfy { GlobalID::Locator.locate_signed(it, for: ActionText::Attachable::LOCATOR_NAME) }
        end
      end

      it "looks up old blobs only on a save whose nodes name one" do
        project = create(:project)
        with_blob, posted = legacy_body_in(project, legacy_blob_upload)
        without = document_in(project)

        reads = { with_blob => posted, without => "<p>Edited</p>" }.map do |document, html|
          count_selects_touching('FROM "active_storage_blobs"') { document.write(html, by: project.created_by, workspace: project.workspace) }
        end

        expect(reads).to match([ be_positive, 0 ])
      end

      it "refuses a node naming a blob its saved body does not embed and no file it holds came from, releasing nothing" do
        project = create(:project)
        document, = legacy_body_in(project, legacy_blob_upload)
        rehome_until_purged
        stored_file = document.stored_files.sole
        posted = ActionText::Attachment.from_attachable(legacy_blob_upload).to_html

        written = Document.find(document.id).write(posted, by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(written.errors.details[:body]).to eq([ { error: :file_pasted } ])
          expect(stored_nodes(document).map { |node| node["sgid"] }).to eq([ stored_file.attachable_sgid ])
          expect(stored_file.reload.holder).to eq(document)
        end
      end

      it "refuses a node naming a purged blob once the file re-homed from it is released" do
        project = create(:project)
        blob = legacy_blob_upload
        document, stale = legacy_body_in(project, blob)
        rehome_until_purged
        Document.find(document.id).write("<p>Image removed</p>", by: project.created_by, workspace: project.workspace)

        written = Document.find(document.id).write(stale, by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(ActiveStorage::Blob.exists?(blob.id)).to be(false)
          expect(written.errors.details[:body]).to eq([ { error: :file_pasted } ])
          expect(document.reload.body.to_plain_text).to eq("Image removed")
        end
      end

      it "never takes a node with an unreadable sgid for a ready file of the document's that was uploaded, not re-homed, even beside a blob's node" do
        project = create(:project)
        document = document_in(project)
        upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)
        document.write(figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)
        upload.reload.process(upload.revision)
        blob = legacy_blob_upload
        document.update!(body: figure(upload.attachable_sgid) + ActionText::Attachment.from_attachable(blob).to_html)
        unrelated = blob.attachable_sgid

        Document.find(document.id).write(figure(upload.attachable_sgid) + figure("not-an-sgid") + figure(unrelated), by: project.created_by, workspace: project.workspace)

        expect(stored_nodes(document).map { |node| node["sgid"] }).to eq([ upload.attachable_sgid, "not-an-sgid", unrelated ])
      end

      it "reads no saved embeds on a save whose nodes name no blob" do
        project = create(:project)
        document = document_in(project)
        upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)
        document.write(figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)

        reads = count_selects_touching(%("active_storage_attachments"."blob_id")) do
          Document.find(document.id).write(figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)
        end

        expect(reads).to eq(0)
      end

      it "never reads a stored file's node for the blob its address names" do
        project = create(:project)
        document = document_in(project)
        upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)
        allow(StoredFile).to receive(:legacy_blob).and_call_original

        document.write(figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(StoredFile).not_to have_received(:legacy_blob)
      end

      it "decrypts no file's details on a save whose nodes name no blob" do
        project = create(:project)
        document = document_in(project)
        upload = waiting_upload(uploader: project.created_by, workspace: project.workspace)
        document.write(figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)
        upload.reload.process(upload.revision)
        allow(ActiveRecord::Encryption.encryptor).to receive(:decrypt).and_call_original

        Document.find(document.id).write(figure(upload.attachable_sgid), by: project.created_by, workspace: project.workspace)

        expect(ActiveRecord::Encryption.encryptor).not_to have_received(:decrypt)
      end

      it "matches no file from a blob's id signed for another purpose, or from an sgid that is not one" do
        project = create(:project)
        blob = legacy_blob_upload
        document, = legacy_body_in(project, blob)
        rehome_until_purged
        forged = blob.to_sgid(for: "another_purpose").to_s

        written = Document.find(document.id).write(figure(forged) + figure("not-an-sgid"), by: project.created_by, workspace: project.workspace)

        aggregate_failures do
          expect(written.errors).to be_empty
          expect(document.reload.stored_files).to be_empty
        end
      end
    end
  end
end
