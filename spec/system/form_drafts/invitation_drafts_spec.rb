# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Form drafts of an invitation", type: :system do
  def sign_in_with_project
    user = create(:user)
    sign_in_via_cookie(user)
    create(:project, workspace: user.workspaces.sole, created_by: user)
  end

  def stored_drafts
    page.evaluate_script("Object.keys(localStorage).filter((key) => key.startsWith('draft:')).length")
  end

  def add_a_second_role
    Role.find_or_create_by!(slug: "viewer", workspace_id: nil) { |role| role.name = "Viewer" }
  end

  def choose_another_role(label)
    find_field(label).all("option", minimum: 2).reject(&:selected?).first.select_option
  end

  it "keeps no draft of a workspace invitation when only the role was chosen" do
    project = sign_in_with_project
    add_a_second_role
    visit new_workspace_invitation_path(project.workspace)

    choose_another_role(I18n.t!("workspaces.invitations.new.role_label"))
    wait_out_draft_autosave_window

    expect(stored_drafts).to eq(0)
  end

  %w[name emails note].each do |field|
    it "keeps a draft of a workspace invitation with only the #{field} written" do
      project = sign_in_with_project
      visit new_workspace_invitation_path(project.workspace)

      fill_in I18n.t!("workspaces.invitations.new.#{field}_label"), with: "Dana"

      wait_for_draft("new_invitation")
    end
  end

  it "keeps no draft of a project invitation when only the role was chosen, and one once there is an address" do
    project = sign_in_with_project
    visit new_workspace_project_invitation_path(project.workspace, project)

    choose_another_role(I18n.t!("workspaces.projects.invitations.new.role_label"))
    wait_out_draft_autosave_window
    expect(stored_drafts).to eq(0)

    fill_in I18n.t!("workspaces.projects.invitations.new.email_label"), with: "dana@example.com"
    wait_for_draft("new_project_invitation")
  end
end
