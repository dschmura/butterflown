require "rails_helper"

# A waiting upload stops counting after an hour, so a save that claims them must count what is processing; see /docs/developer/stored-files.
RSpec.describe StoredFile do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def waiting_upload(kind, project:, age: 5.minutes)
    type = { "audio" => "audio/mpeg", "video" => "video/mp4" }.fetch(kind)
    create(:stored_file, kind:, uploader: project.created_by, workspace: project.workspace, state: "waiting").tap do |stored_file|
      stored_file.upload.attach(io: StringIO.new("#{kind} bytes"), filename: "upload", content_type: type)
      stored_file.update_columns(created_at: age.ago)
    end
  end

  def saved_with(project, stored_files)
    document = create(:resource, project:).resourceable
    html = stored_files.map { |stored_file| %(<action-text-attachment sgid="#{stored_file.attachable_sgid}" content-type="#{stored_file.upload.content_type}"></action-text-attachment>) }.join
    document.write(html, by: project.created_by, workspace: project.workspace)
    document
  end

  StoredFile::WAITING_LIMITS.each_key do |kind|
    describe "claiming #{kind} files" do
      it "claims every file a user has waiting within the limit, in one save" do
        project = create(:project)
        stored_files = Array.new(StoredFile::WAITING_LIMITS.fetch(kind)) { waiting_upload(kind, project:) }

        document = saved_with(project, stored_files)

        expect(document.errors).to be_empty
        expect(stored_files.map { it.reload.state }.uniq).to eq([ "processing" ])
      end

      it "refuses a save that claims more than the limit by uploading in batches an hour apart, claiming none of them" do
        project = create(:project)
        limit = StoredFile::WAITING_LIMITS.fetch(kind)
        stale = Array.new(limit * 2) { waiting_upload(kind, project:, age: 2.hours) }
        fresh = Array.new(limit) { waiting_upload(kind, project:) }
        clear_enqueued_jobs

        document = saved_with(project, stale + fresh)

        expect(document.errors.details[:body]).to eq([ { error: :"#{kind}s_waiting", count: limit } ])
        expect((stale + fresh).map { it.reload.state }.uniq).to eq([ "waiting" ])
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "refuses a save whose own claims would pass the limit, as the files in it count against each other" do
        project = create(:project)
        limit = StoredFile::WAITING_LIMITS.fetch(kind)
        stale = Array.new(limit + 1) { waiting_upload(kind, project:, age: 2.hours) }

        document = saved_with(project, stale)

        expect(document.errors.details[:body]).to eq([ { error: :"#{kind}s_waiting", count: limit } ])
        expect(stale.map { it.reload.state }.uniq).to eq([ "waiting" ])
      end

      it "counts what is already processing against the claim" do
        project = create(:project)
        limit = StoredFile::WAITING_LIMITS.fetch(kind)
        waiting = waiting_upload(kind, project:, age: 2.hours)
        create_list(:stored_file, limit, kind:, uploader: project.created_by, state: "processing")

        document = saved_with(project, [ waiting ])

        expect(document.errors.details[:body]).to eq([ { error: :"#{kind}s_waiting", count: limit } ])
        expect(waiting.reload.state).to eq("waiting")
      end
    end
  end
end
