require "rails_helper"

RSpec.describe "A client's stored files", type: :request do
  include StoredFileFixtures

  def figure_in(shared_with_client:)
    project = create(:project, clientside_enabled: true)
    document = create(:resource, project:, status: "published", shared_with_client:).resourceable
    client = create(:client_access, project:).user
    sign_in(client)
    ready_stored_file(holder: document, workspace: project.workspace, uploader: project.created_by)
  end

  it "serves a client the figure in a document their project shows them" do
    figure = figure_in(shared_with_client: true)

    get served_path(figure)

    expect(response).to have_http_status(:ok)
  end

  it "refuses a client the figure in a document their project keeps from them" do
    figure = figure_in(shared_with_client: false)

    get served_path(figure)

    expect(response).to have_http_status(:not_found)
  end
end
