require "rails_helper"

RSpec.describe "Writing a document in a project", type: :request do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def signed_in_project
    project = create(:project)
    sign_in(project.created_by)
    project
  end

  def waiting_upload(project)
    stored_file = create(:stored_file, uploader: project.created_by, workspace: project.workspace)
    stored_file.upload.attach(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "upload", content_type: "image/jpeg")
    stored_file
  end

  def figure(stored_file)
    %(<action-text-attachment sgid="#{stored_file.attachable_sgid}" content-type="image/jpeg" url="/files/preview" filename="chart.jpg" filesize="2048" alt="A chart"></action-text-attachment>)
  end

  def create_document(project, html)
    post workspace_project_resources_path(project.workspace, project),
         params: { resource: { title: "Quarterly notes", type: "Document" }, document: { body: html } }
  end

  def update_document(resource, html)
    patch workspace_project_resource_path(resource.project.workspace, resource.project, resource),
          params: { resource: { title: resource.title }, document: { body: html } }
  end

  def editor_value(page) = page.find("lexxy-editor", visible: :all)["value"]

  def sgids_in(html) = Nokogiri::HTML5.fragment(html).css("action-text-attachment").map { |node| node["sgid"] }

  def refusal_message = I18n.t("activerecord.errors.models.document.attributes.body.file_from_another_workspace")

  def foreign_upload(project)
    ready_stored_file(uploader: project.created_by, workspace: create(:workspace), holder: create(:document))
  end

  it "claims the image its writer dropped in a new document and stores its node without a url, file name or size" do
    project = signed_in_project
    upload = waiting_upload(project)

    create_document(project, figure(upload))

    document = Resource.find_by!(title: "Quarterly notes").resourceable
    expect(upload.reload).to have_attributes(holder: document, state: "processing")
    expect(StoredFile::ProcessJob).to have_been_enqueued.with(upload, upload.revision)
    expect(stored_nodes(document).sole.attributes.keys).not_to include("url", "filename", "filesize")
  end

  it "claims an image newly added to a document and releases one removed from it" do
    project = signed_in_project
    kept = waiting_upload(project)
    resource = create(:resource, project:, resourceable: create(:document))
    resource.resourceable.write(figure(kept), by: project.created_by, workspace: project.workspace)
    added = waiting_upload(project)

    update_document(resource, figure(added))

    expect(added.reload.holder).to eq(resource.resourceable)
    expect(StoredFile.exists?(kept.id)).to be(false)
  end

  it "refuses a new document naming a file from another workspace, creating nothing and keeping what was typed" do
    project = signed_in_project
    foreign = foreign_upload(project)
    holder = foreign.holder
    html = "<p>Typed words</p>#{figure(foreign)}"
    counts = -> { [ Resource.count, Document.count, StoredFile.count ] }
    clear_enqueued_jobs

    expect { create_document(project, html) }.not_to change(&counts)

    expect(StoredFile::ProcessJob).not_to have_been_enqueued
    expect(foreign.reload).to have_attributes(holder: holder, state: "ready")

    page = Capybara.string(response.body)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(sgids_in(editor_value(page))).to eq(sgids_in(html))
    expect(editor_value(page)).to include("Typed words")
  end

  it "shows the refusal once in the summary and once under the editor, without a field prefix" do
    project = signed_in_project

    create_document(project, figure(foreign_upload(project)))

    page = Capybara.string(response.body)
    expect(page.find("[role='alert']").text.scan(refusal_message).size).to eq(1)
    expect(page.find("#document_body-error")).to have_text(refusal_message, exact: true)
    expect(page).not_to have_text("Body #{refusal_message}")
  end

  it "refuses an update naming a file from another workspace, leaving the stored body and showing what was typed" do
    project = signed_in_project
    resource = create(:resource, project:, resourceable: create(:document, body: "<p>Stored words</p>"))
    html = "<p>New words</p>#{figure(foreign_upload(project))}"

    update_document(resource, html)

    page = Capybara.string(response.body)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(resource.resourceable.reload.body.to_plain_text).to eq("Stored words")
    expect(sgids_in(editor_value(page))).to eq(sgids_in(html))
    expect(page.find("[role='alert']").text.scan(refusal_message).size).to eq(1)
    expect(page.find("#document_body-error")).to have_text(refusal_message, exact: true)
  end

  it "redraws a body refused for a pasted blob without its nodes, by sgid or by address, keeping the rest" do
    project = signed_in_project
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("gps.jpg")), filename: "budget-review.jpg", content_type: "image/jpeg")
    create(:document, body: "<p>Elsewhere</p>#{ActionText::Attachment.from_attachable(blob).to_html}")
    kept = waiting_upload(project)
    pasted = %(<action-text-attachment sgid="#{blob.attachable_sgid}" content-type="image/jpeg"></action-text-attachment>)
    addressed = %(<action-text-attachment content-type="image/jpeg" url="#{RichTextImage.path(blob, [ 1024, 768 ])}"></action-text-attachment>)

    create_document(project, "<p>Typed words</p>#{pasted}#{addressed}#{figure(kept)}")

    value = editor_value(Capybara.string(response.body))
    aggregate_failures do
      expect(response).to have_http_status(:unprocessable_entity)
      expect(value).to include("Typed words")
      expect(sgids_in(value)).to eq([ kept.attachable_sgid ])
      expect(value).not_to include("budget-review")
      expect(value).not_to include(blob.signed_id)
    end
  end

  it "keeps the submitted title and status on a refused update" do
    project = signed_in_project
    resource = create(:resource, project:, title: "Old title", resourceable: create(:document))

    patch workspace_project_resource_path(project.workspace, project, resource),
          params: { resource: { title: "New title", status: "published" },
                    document: { body: figure(foreign_upload(project)) } }

    page = Capybara.string(response.body)
    expect(page.find("input#resource_title").value).to eq("New title")
    expect(page).to have_select("resource_status", selected: "Published")
    expect(resource.reload.title).to eq("Old title")
  end

  it "copies three files, each from a document in a different project of the workspace, in one save" do
    project = signed_in_project
    one_copy, resource = Array.new(2) { create(:resource, project:, resourceable: create(:document)) }
    project.workspace.update!(max_projects: 5)
    lone, *sources = Array.new(4) do
      elsewhere = create(:project, workspace: project.workspace, created_by: project.created_by)
      ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: create(:resource, project: elsewhere).resourceable)
    end

    # Bullet does not see an attachment's blob loaded one by one, so blob reads are compared with a one-copy save's.
    one_copy_selects = count_selects_touching("active_storage_blobs") { update_document(one_copy, figure(lone)) }
    clear_enqueued_jobs
    blob_selects = count_selects_touching("active_storage_blobs") { update_document(resource, sources.map { |source| figure(source) }.join) }

    expect(response).to redirect_to(workspace_project_resource_path(project.workspace, project, resource))
    expect(blob_selects).to eq(one_copy_selects)
    expect(resource.resourceable.stored_files.count).to eq(3)
    expect(StoredFile::ProcessJob).to have_been_enqueued.exactly(3).times
  end

  it "re-renders the submitted figure when a copied file's resource is then refused for its title" do
    project = signed_in_project
    holder = create(:document)
    create(:resource, project:, resourceable: holder)
    held = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder:)
    counts = -> { [ Resource.count, Document.count, StoredFile.count ] }

    expect {
      post workspace_project_resources_path(project.workspace, project),
           params: { resource: { title: "", type: "Document" }, document: { body: figure(held) } }
    }.not_to change(&counts)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(sgids_in(editor_value(Capybara.string(response.body)))).to eq([ held.attachable_sgid ])
  end

  it "re-renders the submitted figure when a copied file's update is then refused for its title" do
    project = signed_in_project
    holder = create(:document)
    create(:resource, project:, resourceable: holder)
    held = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder:)
    resource = create(:resource, project:, resourceable: create(:document))
    counts = -> { StoredFile.count }

    expect {
      patch workspace_project_resource_path(project.workspace, project, resource),
            params: { resource: { title: "" }, document: { body: figure(held) } }
    }.not_to change(&counts)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(sgids_in(editor_value(Capybara.string(response.body)))).to eq([ held.attachable_sgid ])
  end

  it "leaves a document's body alone when an update sends none" do
    project = signed_in_project
    resource = create(:resource, project:, resourceable: create(:document, body: "<p>Stored words</p>"))

    patch workspace_project_resource_path(project.workspace, project, resource),
          params: { resource: { title: "Renamed notes" } }

    expect(resource.reload.title).to eq("Renamed notes")
    expect(resource.resourceable.body.to_plain_text).to eq("Stored words")
  end

  it "points the new and edit editors at the project's upload route" do
    project = signed_in_project
    resource = create(:resource, project:, resourceable: create(:document))
    upload_path = workspace_project_stored_file_uploads_path(project.workspace, project)

    get new_workspace_project_resource_path(project.workspace, project)
    new_url = Capybara.string(response.body).find("lexxy-editor", visible: :all)["data-direct-upload-url"]
    get edit_workspace_project_resource_path(project.workspace, project, resource)
    edit_url = Capybara.string(response.body).find("lexxy-editor", visible: :all)["data-direct-upload-url"]

    expect([ new_url, edit_url ]).to eq([ upload_path, upload_path ])
  end

  describe "saving at most thirty documents in three minutes" do
    # The test cache keeps nothing, so the limiter counts in a store of its own; stubbed after sign-in, so signing in is not counted.
    def count_saves_in_memory
      saves = ActiveSupport::Cache::MemoryStore.new
      allow(Rails.cache).to receive(:increment) { |*args, **options| saves.increment(*args, **options) }
    end

    def save_thirty_times(resource)
      30.times { update_document(resource, "<p>Another draft</p>") }
      expect(response).to redirect_to(workspace_project_resource_path(resource.project.workspace, resource.project, resource))
    end

    def turbo_stream = { "Accept" => "text/vnd.turbo-stream.html, text/html" }

    it "refuses the thirty-first save with a toast and a 429, copying, enqueuing and writing nothing" do
      project = signed_in_project
      resource = create(:resource, project:, resourceable: create(:document))
      held_elsewhere = ready_stored_file(uploader: project.created_by, workspace: project.workspace, holder: create(:resource, project:).resourceable)
      count_saves_in_memory
      save_thirty_times(resource)
      clear_enqueued_jobs

      expect {
        patch workspace_project_resource_path(project.workspace, project, resource),
              params: { resource: { title: resource.title }, document: { body: figure(held_elsewhere) } }, headers: turbo_stream
      }.not_to change(StoredFile, :count)

      expect(response).to have_http_status(:too_many_requests)
      expect(response.body).to include(I18n.t("workspaces.projects.resources.rate_limited"))
      expect(resource.resourceable.reload.body.to_plain_text).to eq("Another draft")
      expect(StoredFile::ProcessJob).not_to have_been_enqueued
    end

    it "refuses a new document past the limit too, sending a form without Turbo back to the project's documents" do
      project = signed_in_project
      count_saves_in_memory
      save_thirty_times(create(:resource, project:, resourceable: create(:document)))

      expect { create_document(project, "<p>One more</p>") }.not_to change(Resource, :count)

      expect(response).to redirect_to(workspace_project_resources_path(project.workspace, project))
      expect(flash[:alert]).to eq(I18n.t("workspaces.projects.resources.rate_limited"))
    end

    it "saves again once three minutes have passed" do
      project = signed_in_project
      resource = create(:resource, project:, resourceable: create(:document))
      count_saves_in_memory
      first_save = Time.current.change(usec: 0)
      travel_to(first_save)
      save_thirty_times(resource)

      travel_to(first_save + 2.minutes + 59.seconds) { update_document(resource, "<p>Too soon</p>") }
      expect(flash[:alert]).to eq(I18n.t("workspaces.projects.resources.rate_limited"))
      travel_to(first_save + 3.minutes + 1.second) { update_document(resource, "<p>Saved later</p>") }

      expect(resource.resourceable.reload.body.to_plain_text).to eq("Saved later")
    end

    it "counts each writer's saves apart" do
      project = signed_in_project
      count_saves_in_memory
      save_thirty_times(create(:resource, project:, resourceable: create(:document)))

      create_document(signed_in_project, "<p>Their own notes</p>")

      expect(Resource.find_by!(title: "Quarterly notes").resourceable.body.to_plain_text).to eq("Their own notes")
    end
  end
end
