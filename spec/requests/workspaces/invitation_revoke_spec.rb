require "rails_helper"

RSpec.describe "Revoking an invitation follows the grant rule", type: :request do
  def owner_and_member_invitations
    owner = create(:membership, :owner)
    workspace = owner.workspace
    for_owner = create(:invitation, invitable: workspace, invited_by: owner.user,
                                    email: "new-owner@example.com", role: Role.system_default!("owner"))
    for_member = create(:invitation, invitable: workspace, invited_by: owner.user,
                                     email: "new-member@example.com", role: Role.system_default!("member"))
    { owner:, workspace:, for_owner:, for_member: }
  end

  it "refuses an admin revoking an Owner invitation" do
    workspace, for_owner = owner_and_member_invitations.values_at(:workspace, :for_owner)
    sign_in(add_member(workspace, role: :admin).user)

    delete workspace_invitation_path(workspace, for_owner)

    expect(for_owner.reload).to be_pending
  end

  it "lets an admin revoke a Member invitation" do
    workspace, for_member = owner_and_member_invitations.values_at(:workspace, :for_member)
    sign_in(add_member(workspace, role: :admin).user)

    delete workspace_invitation_path(workspace, for_member)

    expect(for_member.reload).to be_revoked
  end

  it "lets an owner revoke an Owner invitation" do
    owner, workspace, for_owner = owner_and_member_invitations.values_at(:owner, :workspace, :for_owner)
    sign_in(owner.user)

    delete workspace_invitation_path(workspace, for_owner)

    expect(for_owner.reload).to be_revoked
  end

  it "offers an admin no Revoke on an Owner invitation, and one on a Member invitation" do
    workspace = owner_and_member_invitations.fetch(:workspace)
    sign_in(add_member(workspace, role: :admin).user)

    get workspace_members_path(workspace)

    page = Capybara.string(response.body)
    revoke = ->(email) { I18n.t("workspaces.members.index.pending_invitations.revoke_aria", email: email) }
    expect(page).to have_text("new-owner@example.com")
    expect(page).to have_button(revoke.call("new-member@example.com"))
    expect(page).to have_no_button(revoke.call("new-owner@example.com"))
  end
end
