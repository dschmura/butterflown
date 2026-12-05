require "rails_helper"

RSpec.describe "Agreeing to the code of conduct after an email sign-up", type: :request, community_members: true, taking_part: true do
  def register(token)
    post magic_link_callback_path(token: token), params: { user: { first_name: "Rosa", last_name: "Lind" } }
  end

  it "asks nothing on \"Complete your account\"" do
    allow(Rails.configuration.x.signup).to receive(:mode).and_return(:open)
    token = MagicLinkToken.create_for_email("rosa@example.com")

    get magic_link_callback_path(token: token)

    expect(parsed_page.at_css("input[type=checkbox][name^='user']")).to be_nil
  end

  it "lands a new account on the template's page, like every other way in, then where it was going" do
    allow(Rails.configuration.x.code_of_conduct).to receive(:required).and_return(true)
    community = lakeside
    invitation = community.invitations.create!(email: "rosa@example.com", role: Role.system_default!("member"),
                                               invited_by: member_in(community, :admin))
    get accept_invitation_path(token: invitation.token)

    register(MagicLinkToken.create_for_email("rosa@example.com"))
    follow_redirect!

    rosa = User.find_by!(email_address: "rosa@example.com")
    expect(rosa).not_to be_accepted_code_of_conduct
    expect(request.path).to eq(workspace_path(community))
    expect(response).to redirect_to(code_of_conduct_path)

    patch code_of_conduct_path

    expect(rosa.reload).to be_accepted_code_of_conduct
    expect(response).to redirect_to(workspace_path(community))
  end
end
