# frozen_string_literal: true

require "rails_helper"

# Signing out leaves no draft on the device: not the tab's, and not one another form kept in localStorage.
RSpec.describe "Form drafts on sign-out", type: :system do
  let(:user) { create(:user) }
  let(:workspace) { user.workspaces.sole }
  let(:project) { create(:project, workspace: workspace, created_by: user) }
  let(:draft_key) { "project_#{project.id}:new_resource:document" }

  def drafts(store) = page.evaluate_script("Object.keys(#{store}Storage).filter(k => k.startsWith('draft:v1:'))")

  it "clears a draft another form kept on the device" do
    sign_in_via_form(user)
    visit new_workspace_project_resource_path(workspace, project)
    fill_in I18n.t("workspaces.projects.resources.new.title_label"), with: "Kickoff notes"
    wait_for_draft(draft_key)

    find("#user-menu-button, [aria-controls='user-menu']", match: :first).click
    click_button I18n.t("navigation.sign_out"), match: :first

    expect(page).to have_current_path(new_session_path, ignore_query: true)
    expect(drafts("local")).to be_empty
    expect(drafts("session")).to be_empty
  end
end
