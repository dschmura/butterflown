require "rails_helper"

RSpec.describe "Inviting people already invited or who declined", type: :request do
  def signed_in_owner
    membership = create(:membership, :owner)
    sign_in(membership.user)
    membership
  end

  def owner_role = Role.system_default!("owner")

  def submit(workspace, emails, role: Role.system_default!("member"), **choices)
    post workspace_invitations_path(workspace), params: { invitation: { emails: emails, role_id: role.id, **choices } }
  end

  def warning
    Capybara.string(response.body).find("[data-slot='already-invited']")
  end

  def warning_html_for(email)
    warning.native.to_html.gsub(email, "ADDRESS")
  end

  it "holds a submission naming an invited address" do
    owner = signed_in_owner
    create(:invitation, invitable: owner.workspace, email: "invited@example.com", invited_by: owner.user)

    expect { submit(owner.workspace, "invited@example.com\nnew@example.com", role: Role.system_default!("admin")) }.not_to have_enqueued_mail

    expect(Invitation.count).to eq(1)
    expect(response).to have_http_status(:unprocessable_content)
    expect(warning).to have_text(I18n.t("workspaces.invitations.confirm.nothing_sent"))
    expect(warning).to have_css("li", exact_text: "invited@example.com (invited as Member)")
    expect(warning).to have_no_text("new@example.com")
    page = Capybara.string(response.body)
    expect(page).to have_field(I18n.t("workspaces.invitations.new.emails_label"), with: "invited@example.com\nnew@example.com")
    expect(page).to have_select(I18n.t("workspaces.invitations.new.role_label"), selected: "Admin")
  end

  it "holds the sender's own blocked invitation exactly the same way" do
    owner = signed_in_owner
    create(:invitation, invitable: owner.workspace, email: "live@example.com", invited_by: owner.user)
    create(:invitation, :suppressed, invitable: owner.workspace, email: "ghost@example.com", invited_by: owner.user)
    create(:invitation_block, inviter: owner.user, email: "ghost@example.com")
    submit(owner.workspace, "live@example.com")
    live = warning_html_for("live@example.com")

    submit(owner.workspace, "ghost@example.com")

    expect(response).to have_http_status(:unprocessable_content)
    expect(warning_html_for("ghost@example.com")).to eq(live)
  end

  it "holds a submission naming someone who declined" do
    owner = signed_in_owner
    create(:invitation, :declined, invitable: owner.workspace, email: "declined@example.com", invited_by: owner.user)

    expect { submit(owner.workspace, "declined@example.com") }.not_to change(Invitation, :count)

    expect(response).to have_http_status(:unprocessable_content)
    expect(warning).to have_text(I18n.t("workspaces.invitations.confirm.declined_intro", workspace: "workspace"))
    expect(warning).to have_css("li", exact_text: "declined@example.com")
  end

  it "reads a declined-and-blocked address the same as a plain decline" do
    owner = signed_in_owner
    create(:invitation, :declined, invitable: owner.workspace, email: "plain@example.com", invited_by: owner.user)
    create(:invitation, :declined, invitable: owner.workspace, email: "blocked@example.com", invited_by: owner.user)
    create(:invitation_block, inviter: owner.user, email: "blocked@example.com")
    submit(owner.workspace, "plain@example.com")
    plain = warning_html_for("plain@example.com")

    submit(owner.workspace, "blocked@example.com")

    expect(warning_html_for("blocked@example.com")).to eq(plain)
  end

  it "sends everything when told to include them" do
    owner = signed_in_owner
    create(:invitation, invitable: owner.workspace, email: "invited@example.com", invited_by: owner.user)

    submit(owner.workspace, "invited@example.com\nnew@example.com", existing: "resend", confirmed_emails: [ "invited@example.com" ])

    expect(response).to redirect_to(workspace_members_path(owner.workspace))
    expect(flash[:notice]).to eq("2 invitations sent.")
  end

  it "sends only the new address when told" do
    owner = signed_in_owner
    invitation = create(:invitation, invitable: owner.workspace, email: "invited@example.com", invited_by: owner.user)

    submit(owner.workspace, "invited@example.com\nnew@example.com", existing: "skip", confirmed_emails: [ "invited@example.com" ])

    expect(flash[:notice]).to eq(
      "1 invitation sent. 1 address wasn't sent: it was already a member, already invited, or not a valid email."
    )
    expect(invitation.reload.token).to eq(invitation.token)
  end

  it "warns again when an invited or declined address was added after the warning" do
    owner = signed_in_owner
    create(:invitation, invitable: owner.workspace, email: "invited@example.com", invited_by: owner.user)
    create(:invitation, :declined, invitable: owner.workspace, email: "declined@example.com", invited_by: owner.user)

    expect {
      submit(owner.workspace, "invited@example.com\ndeclined@example.com", existing: "resend",
        confirmed_emails: [ "invited@example.com" ])
    }.not_to have_enqueued_mail

    expect(Invitation.count).to eq(2)
    expect(response).to have_http_status(:unprocessable_content)
    expect(warning).to have_css("li", exact_text: "declined@example.com")
  end

  it "uses one budget across the form and the button" do
    owner = signed_in_owner
    count_rate_limits_in_memory
    submit(owner.workspace, "twice@example.com")
    submit(owner.workspace, "twice@example.com", existing: "resend", confirmed_emails: [ "twice@example.com" ])
    invitation = owner.workspace.invitations.find_by!(email: "twice@example.com")
    post workspace_invitation_resend_path(owner.workspace, invitation)
    token = invitation.reload.token

    submit(owner.workspace, "twice@example.com", existing: "resend", confirmed_emails: [ "twice@example.com" ])
    by_form = flash[:notice]
    post workspace_invitation_resend_path(owner.workspace, invitation)

    expect(by_form).to eq(
      "0 invitations sent. #{I18n.t("workspaces.invitations.create.limited", email: "twice@example.com", count: 3)}"
    )
    expect(flash[:alert]).to eq(I18n.t("invitations.recipient_limit", count: 3))
    expect(invitation.reload.token).to eq(token)
  end

  it "tells a sender they can't send again to a row they have no rights to, live or another inviter's ghost" do
    owner = create(:membership, :owner)
    workspace = owner.workspace
    live = create(:invitation, invitable: workspace, email: "live@example.com", invited_by: owner.user, role: owner_role)
    ghost = create(:invitation, :suppressed, invitable: workspace, email: "ghost@example.com", invited_by: owner.user, role: owner_role)
    sign_in(add_member(workspace, role: :admin).user)
    submit(workspace, "live@example.com")
    lines = [ warning_html_for("live@example.com") ]
    submit(workspace, "ghost@example.com")
    lines << warning_html_for("ghost@example.com")
    tokens = [ live.token, ghost.token ]

    expect {
      submit(workspace, "live@example.com\nghost@example.com", existing: "resend",
        confirmed_emails: %w[live@example.com ghost@example.com])
    }.not_to change(Invitation, :count)

    expect(lines.first).to eq(lines.last)
    expect(lines.first).to include(I18n.t("workspaces.invitations.confirm.cannot_intro"))
    expect([ live.reload.token, ghost.reload.token ]).to eq(tokens)
  end

  it "keeps a way to send an edited list when nothing listed can be sent again" do
    owner = create(:membership, :owner)
    workspace = owner.workspace
    create(:invitation, invitable: workspace, email: "live@example.com", invited_by: owner.user, role: owner_role)
    sign_in(add_member(workspace, role: :admin).user)

    submit(workspace, "live@example.com")

    page = Capybara.string(response.body)
    expect(warning).to have_text(I18n.t("workspaces.invitations.confirm.cannot_intro"))
    expect(page).to have_button(I18n.t("workspaces.invitations.new.submit"))
  end

  it "counts only addresses that would get an invitation as new" do
    owner = signed_in_owner
    create(:invitation, invitable: owner.workspace, email: "invited@example.com", invited_by: owner.user)
    add_member(owner.workspace, user: create(:user, email_address: "member@example.com"))

    submit(owner.workspace, "invited@example.com\nmember@example.com\nnew@example.com")

    page = Capybara.string(response.body)
    expect(page).to have_button(I18n.t("workspaces.invitations.confirm.new_only", count: 1))
    expect(page).to have_button(I18n.t("workspaces.invitations.confirm.include", count: 1))
  end

  it "sends straight away when nobody listed was invited or declined" do
    owner = signed_in_owner

    submit(owner.workspace, "new@example.com")

    expect(response).to redirect_to(workspace_members_path(owner.workspace))
    expect(flash[:notice]).to eq(I18n.t("workspaces.invitations.create.sent", count: 1))
  end
end
