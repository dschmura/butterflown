require "rails_helper"

RSpec.describe "A newcomer gets no community of their own", type: :request do
  it "is what .fork.yml records, which production reads" do
    expect(ForkConfig.read(Rails.root).preset).to eq("none")
  end

  it "gives an invited newcomer only the community they were invited to, and no first-run steps" do
    configure_onboarding(:none)
    stub_signup_mode(:invite_only)
    community = create(:workspace, name: "Lakeside School")
    invitation = create(:invitation, invitable: community, email: "mara@example.com")
    post accept_invitation_path(token: invitation.token)
    token = MagicLinkToken.create_for_email("mara@example.com")

    post magic_link_callback_path(token: token),
         params: { user: { first_name: "Mara", last_name: "Quill" } }

    newcomer = User.find_by!(email_address: "mara@example.com")
    expect(newcomer.workspaces).to contain_exactly(community)
    expect(newcomer.personal_workspace).to be_nil
    get home_path
    expect(response).to have_http_status(:ok)
  end

  it "leaves someone already in a community out of the first-run steps" do
    member = create(:user, :with_zero_workspaces, onboarded_at: nil)
    create(:membership, user: member, workspace: create(:workspace))
    configure_onboarding(:none)
    sign_in(member)

    get home_path

    expect(response).to have_http_status(:ok)
  end

  it "still helps someone in no community start one" do
    newcomer = create(:user, :with_zero_workspaces, onboarded_at: nil)
    configure_onboarding(:none)
    sign_in(newcomer)

    get home_path

    expect(response).to redirect_to(onboarding_path)
  end
end
