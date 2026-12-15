# frozen_string_literal: true

require "rails_helper"

# #754 sets the body's aria contract on the <lexxy-editor> host; screen readers
# read the contenteditable inside it. Lexxy 1.0 rewrote that forwarding (#1278).
RSpec.describe "Lexxy editor aria contract", type: :system do
  it "carries a server-side body error onto the editable textbox" do
    user = create(:user)
    workspace = user.workspaces.sole
    project = create(:project, workspace: workspace, created_by: user)
    sign_in_via_cookie(user)

    # Document#write is the dependency, not the subject: this spec proves only how a body error reaches the editor.
    allow_any_instance_of(Document).to receive(:write) { |doc| doc.tap { doc.errors.add(:body, "is too plain") } }

    visit new_workspace_project_resource_path(workspace, project)
    fill_in I18n.t("workspaces.projects.resources.new.title_label"), with: "Kickoff notes"
    find("lexxy-editor [contenteditable='true']").click
    page.driver.browser.keyboard.type("Agenda")
    click_button I18n.t("workspaces.projects.resources.new.submit")

    expect(page).to have_css("#document_body-error", text: "is too plain", exact_text: true)
    expect(page).to have_css("lexxy-editor [contenteditable='true'][aria-invalid='true']")
    expect(page).to have_css("lexxy-editor [contenteditable='true'][aria-describedby~='document_body-error']")
  end
end
