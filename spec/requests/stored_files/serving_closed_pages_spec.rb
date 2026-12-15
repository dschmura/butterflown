require "rails_helper"

RSpec.describe "Serving a stored file whose page has closed", type: :request do
  include StoredFileFixtures

  it "refuses a deleted document's figure to a member of its project" do
    project = create(:project)
    resource = create(:resource, project:, status: "published")
    figure = ready_stored_file(holder: resource.resourceable, workspace: project.workspace, uploader: project.created_by)
    resource.discard!
    sign_in(project.created_by)

    get served_path(figure)

    expect(response).to have_http_status(:not_found)
  end
end
