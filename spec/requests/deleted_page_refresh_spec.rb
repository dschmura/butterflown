require "rails_helper"

# A page refreshing itself names its own address as the one it came from.
RSpec.describe "A page refreshing after its record is gone", type: :request do
  def expect_home_after_refreshing(path)
    get path, headers: { "Referer" => "http://www.example.com#{path}" }

    expect(response).to redirect_to(root_path)
    expect(flash[:alert]).to eq(I18n.t("errors.not_found"))
  end

  it "goes home from a document, its edit page and a member's edit page" do
    workspace = create(:workspace)
    owner = sign_in_as_owner_of(workspace)
    project = create(:project, workspace: workspace, created_by: owner)
    resource = create(:resource, project: project)
    resource.discard!

    expect_home_after_refreshing(workspace_project_resource_path(workspace, project, resource))
    expect_home_after_refreshing(edit_workspace_project_resource_path(workspace, project, resource, from: "list"))
    expect_home_after_refreshing(edit_workspace_member_path(workspace, id: 999_999))
  end

  it "goes home from an operator's user and workspace pages" do
    sign_in_new_operator

    expect_home_after_refreshing(operations_user_path(999_999))
    expect_home_after_refreshing(operations_workspace_path("gone"))
  end

  it "still goes back to the page a link to the deleted record was on" do
    sign_in_new_operator

    get operations_user_path(999_999), headers: { "Referer" => operations_users_url }

    expect(response).to redirect_to(operations_users_url)
  end

  it "still goes back to the same address after a form there names a missing record" do
    sign_in(create(:user))
    address = settings_session_url(999_999)

    delete address, headers: { "Referer" => address }

    expect(response).to redirect_to(address)
  end

  it "goes home when a page outside a workspace starts refusing its reader" do
    sign_in(create(:user))
    allow(WorkspacePolicy).to receive(:new).and_return(instance_double(WorkspacePolicy, index?: false))

    get workspaces_path, headers: { "Referer" => workspaces_url }

    expect(response).to redirect_to(root_path)
    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
  end
end
