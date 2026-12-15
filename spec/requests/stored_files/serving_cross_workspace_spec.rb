require "rails_helper"

# Review focus 1: the route loads by signed id, so each holder must refuse a member of another workspace itself.
RSpec.describe "Serving a stored file across workspaces", type: :request do
  include StoredFileFixtures

  def signed_in_owner_of_another_workspace
    sign_in_as_owner_of(create(:workspace))
  end

  it "refuses a document figure to an owner of another workspace" do
    project = create(:project)
    document = create(:resource, project:, status: "published").resourceable
    figure = ready_stored_file(holder: document, workspace: project.workspace, uploader: project.created_by)
    signed_in_owner_of_another_workspace

    get served_path(figure)

    expect(response).to have_http_status(:not_found)
  end

  it "refuses a project logo to an owner of another workspace" do
    project = create(:project)
    logo = ready_stored_file(holder: project, workspace: project.workspace, uploader: project.created_by)
    signed_in_owner_of_another_workspace

    get served_path(logo)

    expect(response).to have_http_status(:not_found)
  end

  it "refuses a workspace logo to an owner of another workspace" do
    workspace = create(:workspace)
    logo = ready_stored_file(holder: workspace, workspace:, uploader: add_member(workspace).user)
    signed_in_owner_of_another_workspace

    get served_path(logo)

    expect(response).to have_http_status(:not_found)
  end

  it "refuses an avatar's original to an owner of another workspace" do
    user = create(:user)
    add_member(create(:workspace), user:)
    avatar = ready_stored_file(holder: user, uploader: user)
    signed_in_owner_of_another_workspace

    get stored_file_original_path(avatar.signed_id(purpose: :stored_file))

    expect(response).to have_http_status(:not_found)
  end

  it "refuses an avatar's file to an owner of another workspace" do
    user = create(:user)
    add_member(create(:workspace), user:)
    avatar = ready_stored_file(holder: user, uploader: user)
    signed_in_owner_of_another_workspace

    get served_path(avatar)

    expect(response).to have_http_status(:not_found)
  end

  it "serves the same document figure to a member of its project, so the refusals are not every request failing" do
    project = create(:project)
    document = create(:resource, project:, status: "published").resourceable
    figure = ready_stored_file(holder: document, workspace: project.workspace, uploader: project.created_by)
    sign_in(project.created_by)

    get served_path(figure)

    expect(response).to have_http_status(:ok)
  end
end
