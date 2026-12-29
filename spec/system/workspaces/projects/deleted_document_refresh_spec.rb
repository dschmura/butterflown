require "rails_helper"

RSpec.describe "A document deleted while someone else has it open", type: :system do
  it "takes the reader home and says it is gone when the page refreshes itself" do
    workspace = create(:workspace)
    project = create(:project, workspace: workspace, created_by: sign_in_new_owner_of(workspace))
    resource = create(:resource, project: project)
    open_subscribed_page workspace_project_resource_path(workspace, project, resource)

    resource.discard!
    workspace.update!(name: "Harbor Collective")

    expect(page).to have_text(I18n.t("errors.not_found"), wait: 15)
    expect(page).to have_current_path(root_path)
  end

  it "says so again to a reader who has already been told once" do
    workspace = create(:workspace)
    project = create(:project, workspace: workspace, created_by: sign_in_new_owner_of(workspace))
    gone = create(:resource, project: project).tap(&:discard!)
    visit workspace_project_path(workspace, project)

    2.times do
      page.execute_script("Turbo.visit(arguments[0])", workspace_project_resource_path(workspace, project, gone))

      expect(page).to have_css("#toast-cards", text: I18n.t("errors.not_found"))
      page.evaluate_async_script("setTimeout(arguments[0], 300)")
      expect(page).to have_css("#toast-cards", text: I18n.t("errors.not_found"))
      within("#toast-cards") { find("button").click }
      expect(page).to have_no_css("#toast-cards", text: I18n.t("errors.not_found"))
    end
  end
end
