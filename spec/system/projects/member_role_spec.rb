require "rails_helper"

RSpec.describe "Changing a project member's role", type: :system do
  def project_with_editor
    creator = create(:user, first_name: "Cora", last_name: "Creator")
    project = create(:project, created_by: creator)
    editor = create(:user, first_name: "Eddie", last_name: "Editor")
    create(:project_membership, project: project, user: editor)
    [ project, creator, editor ]
  end

  it "lets the project's creator make an editor a viewer" do
    project, creator, editor = project_with_editor
    sign_in_via_cookie(creator)

    visit workspace_project_memberships_path(project.workspace, project)
    select "Viewer", from: "Role for Eddie Editor"
    click_button "Change role for Eddie Editor"

    expect(page).to have_text(I18n.t("workspaces.projects.memberships.update.role_updated"))
    expect(project.project_memberships.find_by(user: editor).role).to eq("viewer")
    expect(page).to have_select("Role for Eddie Editor", selected: "Viewer")
    expect_aaa_in_both_themes
  end

  it "shows an editor the roles as text, with nothing to change" do
    project, _creator, editor = project_with_editor
    sign_in_via_cookie(editor)

    visit workspace_project_memberships_path(project.workspace, project)

    expect(page).to have_css("td", text: "Creator")
    expect(page).to have_no_select
    expect(page).to have_no_button(text: /Change role/)
  end
end
