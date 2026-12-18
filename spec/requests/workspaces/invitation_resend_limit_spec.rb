require "rails_helper"

RSpec.describe "Resending an invitation past the limit for its address", type: :request do
  def signed_in_owner
    membership = create(:membership, :owner)
    sign_in(membership.user)
    count_rate_limits_in_memory
    membership
  end

  def resend(invitation, times: 1)
    times.times { post workspace_invitation_resend_path(invitation.invitable, invitation) }
  end

  def still_allowed?(email, workspace)
    Array.new(3) { EmailRecipientThrottle.allow!(email, kind: :invitation, workspace: workspace) }.all?
  end

  it "refuses a fourth resend and keeps the link" do
    owner = signed_in_owner
    invitation = create(:invitation, invitable: owner.workspace, invited_by: owner.user)
    resend(invitation, times: 3)
    token = invitation.reload.token

    expect { resend(invitation) }.not_to have_enqueued_mail

    expect(response).to redirect_to(workspace_members_path(owner.workspace))
    expect(flash[:alert]).to eq(I18n.t("invitations.recipient_limit", count: 3))
    expect(invitation.reload.token).to eq(token)
    follow_redirect!
    expect(response.body).to include(CGI.escapeHTML(I18n.t("invitations.recipient_limit", count: 3)))
  end

  it "gives a blocked address the same refusal" do
    owner = signed_in_owner
    invitation = create(:invitation, :suppressed, invitable: owner.workspace, invited_by: owner.user)
    create(:invitation_block, inviter: owner.user, email: invitation.email)
    resend(invitation, times: 3)
    token = invitation.reload.token

    expect { resend(invitation) }.not_to have_enqueued_mail

    expect(flash[:alert]).to eq(I18n.t("invitations.recipient_limit", count: 3))
    expect(invitation.reload.token).to eq(token)
  end

  it "spends nothing on a resend the sender may not make" do
    owner = create(:membership, :owner)
    invitation = create(:invitation, invitable: owner.workspace, invited_by: owner.user, role: Role.system_default!("owner"))
    sign_in(add_member(owner.workspace, role: :admin).user)
    count_rate_limits_in_memory
    resend(invitation)
    sign_in(owner.user)

    expect { resend(invitation, times: 3) }.to have_enqueued_mail(InvitationMailer, :invite).exactly(3).times
  end

  it "spends nothing on a resend of an invitation that is no longer pending" do
    owner = signed_in_owner
    invitation = create(:invitation, :accepted, invitable: owner.workspace, invited_by: owner.user)

    resend(invitation)

    expect(still_allowed?(invitation.email, owner.workspace)).to be true
  end

  it "never limits a magic-link invitation" do
    owner = signed_in_owner
    invitation = create(:invitation, :magic_link, invitable: owner.workspace, invited_by: owner.user)
    resend(invitation, times: 3)
    token = invitation.reload.token

    resend(invitation)

    expect(flash[:notice]).to eq(I18n.t("workspaces.invitations.resends.create.magic_link_refreshed"))
    expect(invitation.reload.token).not_to eq(token)
  end
end
