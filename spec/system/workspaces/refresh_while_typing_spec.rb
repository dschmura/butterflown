require "rails_helper"

# A change by one member refreshes every open page in the workspace. Here it's the workspace's name in capitals:
# the sidebar shows when the refresh has landed, and the page's address stays the same.
RSpec.describe "A page refreshing while someone fills in a form", type: :system do
  def open_page(path)
    visit path

    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all, minimum: 2)
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)
  end

  def refresh_open_pages_of(workspace)
    workspace.update!(name: workspace.name.upcase)

    expect(page).to have_css("[id^='workspace-name-heading']", text: workspace.name, wait: 15)
  end

  def new_project_name = I18n.t("workspaces.projects.new.name_label")

  def edit_description = I18n.t("workspaces.projects.edit.description_label")

  it "keeps the words typed into a form, and offers no draft of them" do
    workspace = create(:workspace, name: "Harbor")
    sign_in_new_owner_of(workspace)
    open_page new_workspace_project_path(workspace)
    fill_in new_project_name, with: "Harvest supper"
    fill_in I18n.t("workspaces.projects.new.description_label"), with: "Bring a dish"
    expect(page).to have_no_text(I18n.t("form_draft.notice"))
    Timeout.timeout(5) { sleep 0.05 until page.evaluate_script("Object.keys(localStorage).some((key) => key.startsWith('draft:'))") }

    refresh_open_pages_of(workspace)

    expect(page).to have_field(new_project_name, with: "Harvest supper")
    expect(page).to have_field(I18n.t("workspaces.projects.new.description_label"), with: "Bring a dish")
    expect(page).to have_no_text(I18n.t("form_draft.notice"))
  end

  it "keeps what is being written in the document editor, and saves it" do
    workspace = create(:workspace, name: "Harbor")
    owner = sign_in_new_owner_of(workspace)
    project = create(:project, workspace: workspace, created_by: owner)
    open_page new_workspace_project_resource_path(workspace, project)
    fill_in I18n.t("workspaces.projects.resources.new.title_label"), with: "Minutes"
    find("lexxy-editor [contenteditable=true]").click
    page.send_keys("We agreed on Tuesday")

    refresh_open_pages_of(workspace)
    page.send_keys(" at noon")
    click_button I18n.t("workspaces.projects.resources.new.submit")

    expect(page).to have_css("h1", text: "Minutes")
    expect(page).to have_text("We agreed on Tuesday at noon")
  end

  it "still brings a form nobody has changed up to date" do
    workspace = create(:workspace, name: "Harbor")
    owner = sign_in_new_owner_of(workspace)
    project = create(:project, workspace: workspace, created_by: owner, description: "Bring a dish")
    open_page edit_workspace_project_path(workspace, project)

    project.update!(description: "Bring a chair")

    expect(page).to have_field(edit_description, with: "Bring a chair", wait: 15)
  end

  it "shows the server's answer once the form is sent, and refreshes it again after that" do
    workspace = create(:workspace, name: "Harbor")
    owner = sign_in_new_owner_of(workspace)
    project = create(:project, workspace: workspace, created_by: owner, description: "Bring a dish")
    open_page edit_workspace_project_path(workspace, project)
    fill_in I18n.t("workspaces.projects.edit.name_label"), with: "x" * 256
    click_button I18n.t("workspaces.projects.edit.submit")
    expect(page).to have_css("[aria-invalid=true]")

    project.update!(description: "Bring a chair")

    expect(page).to have_field(edit_description, with: "Bring a chair", wait: 15)
  end
end
