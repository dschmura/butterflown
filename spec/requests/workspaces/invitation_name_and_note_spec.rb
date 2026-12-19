require "rails_helper"

RSpec.describe "Inviting someone by name, with a note", type: :request do
  def signed_in_owner
    membership = create(:membership, :owner)
    sign_in(membership.user)
    membership
  end

  def submit(workspace, **fields)
    post workspace_invitations_path(workspace), params: { invitation: { role_id: Role.system_default!("member").id, **fields } }
  end

  def page = Capybara.string(response.body)

  it "offers a name and a note on the invite form" do
    owner = signed_in_owner

    get new_workspace_invitation_path(owner.workspace)

    expect(page).to have_field(I18n.t("workspaces.invitations.new.name_label"), type: "text")
    expect(page).to have_field(I18n.t("workspaces.invitations.new.note_label"), type: "textarea")
  end

  it "puts the name and note on the invitation it sends" do
    owner = signed_in_owner

    submit(owner.workspace, emails: "cleo@example.com", invitee_name: "Cleo Hart", note: "We met at the planning day.")

    expect(response).to redirect_to(workspace_members_path(owner.workspace))
    expect(Invitation.find_by!(email: "cleo@example.com")).to have_attributes(invitee_name: "Cleo Hart", note: "We met at the planning day.")
  end

  it "comes back with an error summary, keeping what was typed, when a name has several addresses" do
    owner = signed_in_owner

    submit(owner.workspace, emails: "cleo@example.com, sam@example.com", invitee_name: "Cleo Hart", note: "Hello both.")

    expect(response).to have_http_status(:unprocessable_content)
    expect(page.find("[data-slot='error-summary']")).to have_text("Their name goes with one address")
    expect(page).to have_field(I18n.t("workspaces.invitations.new.note_label"), with: "Hello both.")
    expect(Invitation.count).to eq(0)
  end

  it "keeps the name and note through the already-invited question" do
    owner = signed_in_owner
    create(:invitation, invitable: owner.workspace, email: "invited@example.com", invited_by: owner.user)

    submit(owner.workspace, emails: "invited@example.com", note: "Still keen to have you.")

    expect(page).to have_css("[data-slot='already-invited']")
    expect(page).to have_field(I18n.t("workspaces.invitations.new.note_label"), with: "Still keen to have you.")
  end

  it "shows the name on the Members page while the invitation waits" do
    owner = signed_in_owner
    invitation = create(:invitation, invitable: owner.workspace, invited_by: owner.user, invitee_name: "Cleo Hart")

    get workspace_members_path(owner.workspace)

    expect(page.find("##{ActionView::RecordIdentifier.dom_id(invitation)}")).to have_text("Cleo Hart")
  end

  it "shows the note to the invitee on the invitation page, as the sender wrote it" do
    owner = signed_in_owner
    invitation = create(:invitation, invitable: owner.workspace, invited_by: owner.user, note: "We met at <b>the planning day</b>.")
    reset!

    get accept_invitation_path(token: invitation.token)

    expect(page).to have_css("blockquote", exact_text: "We met at <b>the planning day</b>.")
  end

  it "leaves the note out of the invitation email" do
    owner = signed_in_owner
    invitation = create(:invitation, invitable: owner.workspace, invited_by: owner.user, note: "We met at the planning day.")

    mail = InvitationMailer.with(invitation: invitation).invite

    expect(mail.body.encoded).not_to include("planning day")
  end
end
