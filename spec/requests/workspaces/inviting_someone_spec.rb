require "rails_helper"

RSpec.describe "Inviting someone to a community", type: :request, community_members: true, taking_part: true do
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
end
