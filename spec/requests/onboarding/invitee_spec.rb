require "rails_helper"

# Under :none an invitee is not a first-run user — the wizard exists for the
# self-signup who has nowhere to go. Left unstamped, an invited Member was
# funnelled into the invite step, refused by InvitationPolicy, redirected to
# the workspace, and funnelled again: "redirected you too many times".
RSpec.describe "Onboarding · invitees", type: :request do
  before { allow(TenancyConfig).to receive(:onboarding).and_return(:none) }

  # Membership before project: the project factory seats its creator.
  def owned_workspace
    owner = create(:user, :with_zero_workspaces, onboarded_at: Time.current)
    workspace = create(:workspace)
    create(:membership, :owner, user: owner, workspace: workspace)
    create(:project, workspace: workspace, created_by: owner)
    [ workspace, owner ]
  end

  def accept_as(role, workspace:, owner:)
    invitee = create(:user, :with_zero_workspaces)
    create(:invitation, invitable: workspace, role: role, invited_by: owner, email: invitee.email_address)
      .accept!(invitee)
    invitee
  end

  it "lands an invited Member on their workspace, never in the wizard" do
    workspace, owner = owned_workspace
    member_role = Role.system_default!("member")
    invitee = accept_as(member_role, workspace: workspace, owner: owner)
    sign_in(invitee)

    get new_session_path
    expect(response).not_to redirect_to(onboarding_path)
    # A new member takes the community's joining steps, not the template's wizard.
    get workspace_path(workspace)
    expect(response).to redirect_to(workspace_joining_path(workspace))
    get workspace_joining_path(workspace)
    expect(response).to have_http_status(:ok)
    expect(invitee.reload).to be_onboarded
  end

  it "shows an invited Admin no first-run wizard for a workspace they did not set up" do
    workspace, owner = owned_workspace
    admin_role = Role.system_default!("admin")
    invitee = accept_as(admin_role, workspace: workspace, owner: owner)
    sign_in(invitee)

    get new_onboarding_team_path
    expect(response).to redirect_to(root_path)
  end

  # Data that predates the stamp, or any future refusal inside the wizard: a
  # refused step leaves the wizard for good instead of bouncing back into it.
  it "leaves the wizard on a refusal instead of bouncing back into it" do
    workspace, owner = owned_workspace
    member_role = Role.system_default!("member")
    invitee = accept_as(member_role, workspace: workspace, owner: owner)
    invitee.update_column(:onboarded_at, nil)
    sign_in(invitee)

    get new_onboarding_team_path
    expect(response).to redirect_to(workspace_path(workspace))
    expect(invitee.reload).to be_onboarded
    # A new member takes the community's joining steps, not the template's wizard.
    get workspace_path(workspace)
    expect(response).to redirect_to(workspace_joining_path(workspace))
    get workspace_joining_path(workspace)
    expect(response).to have_http_status(:ok)
  end
end
