require "rails_helper"

RSpec.describe "Inviting someone to a community", type: :request, community_members: true, taking_part: true do
  it "asks for a name, an email, what they can do and an optional note" do
    community = lakeside
    admin = create(:user, first_name: "Pat", last_name: "Moreno")
    create(:membership, :admin, user: admin, workspace: community)
    sign_in(admin)

    get new_workspace_invitation_path(community)

    expect(parsed_page.at_css("h1").text).to include(I18n.t("workspaces.invitations.new.title"))
    expect(parsed_page.at_css("input[name='invitation[invitee_name]']")).to be_present
    expect(parsed_page.at_css("input[type=email][name='invitation[emails]']")).to be_present
    expect(parsed_page.at_css("select[name='invitation[role_id]']")).to be_present
    expect(parsed_page.at_css("textarea[name='invitation[note]']")).to be_present
  end

  it "keeps the name and note with the invitation, encrypted, and shows the name on the People screen" do
    community = lakeside
    admin = create(:user, first_name: "Pat", last_name: "Moreno")
    create(:membership, :admin, user: admin, workspace: community)
    sign_in(admin)

    role = Role.system_default!("member")

    post workspace_invitations_path(community), params: {
      invitation: { invitee_name: "Cleo Hart", emails: "cleo@example.com", role_id: role.id, note: "You were in the 1996 rowing crew with me." }
    }

    invitation = Invitation.find_by!(email: "cleo@example.com")
    expect(invitation).to have_attributes(invitee_name: "Cleo Hart", note: "You were in the 1996 rowing crew with me.")
    raw = Invitation.connection.select_one("SELECT invitee_name, note FROM invitations WHERE id = #{invitation.id}")
    expect(raw.values.join).not_to include("Cleo", "rowing")

    get workspace_members_path(community)
    expect(parsed_page.at_css("##{ActionView::RecordIdentifier.dom_id(invitation)}").text).to include("Cleo Hart")
  end

  it "shows the invitee who invited them, to which community, and the note, before they choose" do
    community = lakeside
    admin = create(:user, first_name: "Pat", last_name: "Moreno")
    create(:membership, :admin, user: admin, workspace: community)
    sign_in(admin)

    invitation = community.invitations.create!(email: "cleo@example.com", role: Role.system_default!("member"), invited_by: admin,
                                               invitee_name: "Cleo Hart", note: "You were in the 1996 rowing crew with me.")
    reset!

    get accept_invitation_path(token: invitation.token)

    expect(parsed_page.at_css("h1").text).to eq(I18n.t("invitation_accepts.show.title_to", community: "Lakeside School"))
    expect(parsed_page.text).to include("Pat Moreno")
    expect(parsed_page.at_css("blockquote").text).to include("You were in the 1996 rowing crew with me.")
    expect(parsed_page.at_css("a[href='#{code_of_conduct_path}']")).to be_present
    continue = parsed_page.css("#main-content a[href='#{new_session_path}']")
    expect(continue.map(&:text).map(&:strip)).to eq([ I18n.t("invitation_accepts.show.continue_with_email") ])
    expect(continue.first["class"]).to include("btn-primary")
  end

  it "lets the name and note go once the invitation is accepted" do
    community = lakeside
    admin = create(:user, first_name: "Pat", last_name: "Moreno")
    create(:membership, :admin, user: admin, workspace: community)
    sign_in(admin)

    invitation = community.invitations.create!(email: "cleo@example.com", role: Role.system_default!("member"), invited_by: admin,
                                               invitee_name: "Cleo Hart", note: "You were in the 1996 rowing crew with me.")

    invitation.accept!(create(:user, email_address: "cleo@example.com"))

    expect(invitation.reload).to have_attributes(status: "accepted", invitee_name: nil, note: nil)
  end

  it "comes back with an error summary, keeping what was typed, when the form is missing an address or runs long" do
    community = lakeside
    admin = create(:user, first_name: "Pat", last_name: "Moreno")
    create(:membership, :admin, user: admin, workspace: community)
    sign_in(admin)

    post workspace_invitations_path(community), params: {
      invitation: { invitee_name: "C" * 101, emails: "", role_id: Role.system_default!("member").id, note: "We rowed together." }
    }

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.css("[data-slot='error-summary'] li").map { |item| item.text.strip }).to contain_exactly(
      I18n.t("activerecord.errors.models.invitation.attributes.emails.blank"),
      I18n.t("activerecord.errors.models.invitation.attributes.invitee_name.too_long", count: 100)
    )
    expect(parsed_page.at_css("textarea[name='invitation[note]']").text.strip).to eq("We rowed together.")
    expect(Invitation.count).to eq(0)
  end
end
