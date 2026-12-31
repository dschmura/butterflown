require "rails_helper"

RSpec.describe PurgeDeletedRecordsJob do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def delete_long_ago(record) = record.tap { it.update_columns(discarded_at: 1.year.ago) }

  def document_with_file(project, **attributes)
    resource = create(:resource, project:, **attributes)
    [ resource, ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: resource.resourceable) ]
  end

  def set_retention(value) = stub_const("ENV", ENV.to_h.merge("DELETED_RETENTION_DAYS" => value))

  it "removes documents, projects and workspaces deleted over 30 days ago, and keeps the rest" do
    project = create(:project)
    gone = [ create(:resource, project:), create(:project, workspace: project.workspace), create(:workspace) ].each { delete_long_ago(it) }
    kept = [ create(:resource, project:), create(:project, workspace: project.workspace), create(:workspace) ]
    recent = [ create(:resource, project:), create(:project, workspace: project.workspace), create(:workspace) ].each { it.update_columns(discarded_at: 29.days.ago) }

    described_class.perform_now

    expect(gone.map { it.class.exists?(it.id) }).to all(be(false))
    expect((kept + recent).map { it.class.exists?(it.id) }).to all(be(true))
  end

  it "frees the bytes of a deleted project's documents, which were never deleted themselves" do
    project = create(:project)
    document_with_file(project)
    delete_long_ago(project)

    perform_enqueued_jobs { described_class.perform_now }

    expect(ActiveStorage::Blob.count).to eq(0)
    expect(project.workspace.storage_used).to eq(0)
  end

  it "empties a deleted workspace" do
    project = create(:project)
    document_with_file(project)
    workspace = project.workspace
    delete_long_ago(project)
    delete_long_ago(workspace)

    perform_enqueued_jobs { described_class.perform_now }

    expect([ Workspace.exists?(workspace.id), StoredFile.exists?(workspace_id: workspace.id), ActivityLog.exists?(workspace_id: workspace.id) ]).to all(be(false))
    expect(User.exists?(project.created_by_id)).to be(true)
  end

  it "keeps a copy made from a document that is gone, original and all" do
    project = create(:project)
    source, file = document_with_file(project)
    copy = file.copy_for(holder: create(:resource, project:).resourceable, workspace: project.workspace, by: project.created_by)
    perform_enqueued_jobs
    delete_long_ago(source)

    perform_enqueued_jobs { described_class.perform_now }

    expect(StoredFile.exists?(file.id)).to be(false)
    expect(copy.reload).to have_attributes(state: "ready", copied_from_id: nil)
    expect(copy.original.blob.download).to be_present
  end

  it "never touches a removed member, a client whose access ended, a removed passkey or a former operator" do
    records = [ create(:membership), create(:client_access), create(:webauthn_credential), Operatorship.grant!(user: create(:user)) ]
    records = records.map { it.is_a?(ApplicationRecord) ? it : Operatorship.last }.each { delete_long_ago(it) }

    described_class.perform_now

    expect(records.map { it.class.exists?(it.id) }).to all(be(true))
  end

  it "reports one it can't remove, and carries on" do
    stuck, other = Array.new(2) { delete_long_ago(create(:project)) }
    allow_any_instance_of(Project).to receive(:destroy!).and_wrap_original do |destroy|
      raise ActiveRecord::InvalidForeignKey, "a fork's own table" if destroy.receiver.id == stuck.id

      destroy.call
    end
    allow(Rails.error).to receive(:report)

    described_class.perform_now

    expect(Project.where(id: [ stuck.id, other.id ])).to contain_exactly(stuck)
    expect(Rails.error).to have_received(:report).with(an_instance_of(ActiveRecord::InvalidForeignKey), hash_including(handled: true, context: { record: "Project##{stuck.id}" })).once
  end

  it "removes nothing when told never" do
    project = delete_long_ago(create(:project))
    set_retention("never")

    described_class.perform_now

    expect(Project.exists?(project.id)).to be(true)
  end

  it "removes nothing when the setting can't be read, and reports it" do
    project = delete_long_ago(create(:project))
    set_retention("30d")
    allow(Rails.error).to receive(:report)

    described_class.perform_now

    expect(Project.exists?(project.id)).to be(true)
    expect(Rails.error).to have_received(:report).with(an_instance_of(DeletedRetention::Unreadable), hash_including(handled: true)).once
  end
end
