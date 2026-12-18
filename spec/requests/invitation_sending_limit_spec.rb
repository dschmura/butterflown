require "rails_helper"

RSpec.describe "One budget of invitation submissions per person", type: :request do
  include ActiveJob::TestHelper

  def signed_in_owner = create(:membership, :owner).tap { |membership| sign_in(membership.user) }

  def invite_to_workspace(workspace, email)
    post workspace_invitations_path(workspace),
         params: { invitation: { emails: email, role_id: Role.system_default!("member").id } }
  end

  def client_project_in(workspace, owner)
    create(:project, workspace: workspace, created_by: owner, clientside_enabled: true)
  end

  def limit_message = I18n.t("invitations.rate_limited")

  it "refuses the eleventh submission in three minutes, inviting no one" do
    owner = signed_in_owner
    count_rate_limits_in_memory
    10.times { |n| invite_to_workspace(owner.workspace, "first#{n}@example.com") }
    clear_enqueued_jobs

    expect { invite_to_workspace(owner.workspace, "eleventh@example.com") }.not_to change(Invitation, :count)

    expect(enqueued_jobs).to be_empty
    expect(response).to have_http_status(:redirect)
    expect(flash[:alert]).to eq(limit_message)
  end

  it "lets the tenth through" do
    owner = signed_in_owner
    count_rate_limits_in_memory
    9.times { |n| invite_to_workspace(owner.workspace, "first#{n}@example.com") }

    expect { invite_to_workspace(owner.workspace, "tenth@example.com") }.to change(Invitation, :count).by(1)
  end

  it "spends the same budget on a project invitation" do
    owner = signed_in_owner
    project = client_project_in(owner.workspace, owner.user)
    count_rate_limits_in_memory
    10.times { |n| invite_to_workspace(owner.workspace, "first#{n}@example.com") }

    post workspace_project_invitations_path(owner.workspace, project),
         params: { invitation: { email: "collaborator@example.com", project_role: "editor" } }

    expect(flash[:alert]).to eq(limit_message)
    expect(Invitation.where(email: "collaborator@example.com")).to be_empty
  end

  it "spends the same budget on a client invitation" do
    owner = signed_in_owner
    project = client_project_in(owner.workspace, owner.user)
    count_rate_limits_in_memory
    10.times { |n| invite_to_workspace(owner.workspace, "first#{n}@example.com") }

    post workspace_project_client_invitations_path(owner.workspace, project),
         params: { client_invitation: { email: "client@example.com" } }

    expect(flash[:alert]).to eq(limit_message)
    expect(Invitation.where(email: "client@example.com")).to be_empty
  end

  it "gives a second person their own budget" do
    owner = signed_in_owner
    count_rate_limits_in_memory
    10.times { |n| invite_to_workspace(owner.workspace, "first#{n}@example.com") }
    sign_in(add_member(owner.workspace, role: :admin).user)

    expect { invite_to_workspace(owner.workspace, "theirs@example.com") }.to change(Invitation, :count).by(1)
  end

  it "leaves resending on its own budget" do
    owner = signed_in_owner
    invitation = create(:invitation, invitable: owner.workspace, invited_by: owner.user)
    count_rate_limits_in_memory
    10.times { |n| invite_to_workspace(owner.workspace, "first#{n}@example.com") }

    post workspace_invitation_resend_path(owner.workspace, invitation)

    expect(flash[:notice]).to eq(I18n.t("workspaces.invitations.resends.create.resent"))
  end

  it "limits the team step of onboarding" do
    allow(TenancyConfig).to receive(:onboarding).and_return(:none)
    founder = create(:user, :with_zero_workspaces)
    workspace = create(:workspace)
    create(:project, workspace: workspace)
    sign_in_as_owner_of(workspace, user: founder)
    count_rate_limits_in_memory
    10.times { post onboarding_team_path, params: { invitation: { emails: "", role_id: Role.system_default!("member").id } } }

    post onboarding_team_path, params: { invitation: { emails: "teammate@example.com", role_id: Role.system_default!("member").id } }

    expect(flash[:alert]).to eq(limit_message)
    expect(Invitation.where(email: "teammate@example.com")).to be_empty
  end
end
