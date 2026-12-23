require "rails_helper"

RSpec.describe "A project's dialogs while the page refreshes itself", type: :system do
  def expect_to_stay_open(path, trigger:, message:, workspace:)
    open_subscribed_page path
    click_button trigger
    expect(page).to have_css("dialog:modal", text: message)

    refresh_open_pages_of(workspace)

    expect(page).to have_css("dialog:modal", text: message)
    click_button I18n.t("modals.cancel")
    expect(page).to have_no_css("dialog:modal", visible: :all)
  end

  it "keeps the archive and delete dialogs of a project open" do
    workspace = create(:workspace)
    project = create(:project, workspace: workspace, created_by: sign_in_new_owner_of(workspace))

    expect_to_stay_open edit_workspace_project_path(workspace, project), workspace: workspace,
      trigger: I18n.t("workspaces.projects.archive.trigger"), message: I18n.t("workspaces.projects.archive.confirm")
    workspace.update!(name: "Harbor")
    expect_to_stay_open edit_workspace_project_path(workspace, project), workspace: workspace,
      trigger: I18n.t("workspaces.projects.destroy.trigger"), message: I18n.t("workspaces.projects.destroy.confirm")
  end

  it "keeps the delete dialog of a resource open" do
    workspace = create(:workspace)
    project = create(:project, workspace: workspace, created_by: sign_in_new_owner_of(workspace))
    resource = create(:resource, project: project)

    expect_to_stay_open workspace_project_resource_path(workspace, project, resource), workspace: workspace,
      trigger: I18n.t("workspaces.projects.resources.show.delete"), message: I18n.t("workspaces.projects.resources.destroy.confirm")
  end
end
