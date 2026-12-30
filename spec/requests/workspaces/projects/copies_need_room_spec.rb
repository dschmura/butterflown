require "rails_helper"

RSpec.describe "Saving a document that copies files from another", type: :request do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def ready_elsewhere(project, **attributes)
    ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: create(:resource, project:).resourceable, **attributes)
  end

  def save_naming(project, *stored_files, words: "")
    resource = create(:resource, project:, resourceable: create(:document))
    nodes = stored_files.map { |stored_file| %(<action-text-attachment sgid="#{stored_file.attachable_sgid}" content-type="image/jpeg" alt="A chart"></action-text-attachment>) }
    patch workspace_project_resource_path(project.workspace, project, resource), params: { resource: { title: "A chart" }, document: { body: "#{words}#{nodes.join}" } }
    resource.resourceable
  end

  def full_message = I18n.t("activerecord.errors.models.document.attributes.body.storage_full")

  it "refuses copies the workspace has no room for, copying nothing" do
    project = writing_project
    source = ready_elsewhere(project)
    leave_room_for(project.workspace, source.original.byte_size - 1)

    document = save_naming(project, source)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.body).to include(full_message)
    expect(document.stored_files).to be_empty
  end

  it "takes a copy that just fits" do
    project = writing_project
    source = ready_elsewhere(project)
    leave_room_for(project.workspace, source.original.byte_size)

    document = save_naming(project, source)

    expect(document.stored_files.count).to eq(1)
  end

  it "adds up every copy the save makes" do
    project = writing_project
    sources = Array.new(2) { ready_elsewhere(project) }
    leave_room_for(project.workspace, sources.first.original.byte_size)

    document = save_naming(project, *sources)

    expect(document.stored_files).to be_empty
  end

  it "counts copies an earlier save queued, whose bytes aren't stored yet" do
    project = writing_project
    source = ready_elsewhere(project)
    leave_room_for(project.workspace, source.original.byte_size * 3 / 2)

    first, second = Array.new(2) { save_naming(project, source) }

    expect(first.stored_files.count).to eq(1)
    expect(second.stored_files).to be_empty
    expect(response.body).to include(full_message)
  end

  it "spends none of the writer's budget of new files on the refused save" do
    project = writing_project
    source = ready_elsewhere(project)
    leave_room_for(project.workspace, 0)
    allow(StoredFile::NewFileBudget).to receive(:spend).and_call_original

    save_naming(project, source)

    expect(StoredFile::NewFileBudget).not_to have_received(:spend)
  end

  it "still saves words in a workspace already over its limit" do
    project = writing_project
    ready_elsewhere(project)
    allow(StoredFiles.config).to receive(:workspace_storage).and_return(1)

    document = save_naming(project, words: "<p>Only words.</p>")

    expect(document.reload.body.to_plain_text).to include("Only words.")
  end
end
