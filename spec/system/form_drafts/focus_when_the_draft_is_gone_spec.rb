require "rails_helper"

RSpec.describe "Recovering a draft that another tab has used up", type: :system do
  it "leaves focus in the form" do
    user = create(:user)
    sign_in_via_cookie(user)
    project = create(:project, workspace: user.workspaces.sole, created_by: user)
    title = I18n.t("workspaces.projects.resources.new.title_label")
    visit new_workspace_project_resource_path(project.workspace, project)
    fill_in title, with: "Kickoff notes"
    wait_for_draft("project_#{project.id}:new_resource:document")
    visit new_workspace_project_resource_path(project.workspace, project)
    recover = find_button(I18n.t("form_draft.recover"))
    page.execute_script("localStorage.clear()")

    recover.execute_script("this.focus()")
    cdp_press("Enter")

    expect(page).to have_no_button(I18n.t("form_draft.recover"))
    expect(cdp_evaluate("document.activeElement.id")).to eq(find_field(title)["id"])
  end
end
