require "rails_helper"

RSpec.describe "Where signing in lands", type: :request, community_members: true do
  it "lands a member on My Butterflown" do
    member = member_in(lakeside)

    post session_path, params: { email_address: member.email_address, password: "SecureP@ssw0rd123!" }

    expect(response).to redirect_to(home_path)
  end

  it "leaves someone in no community yet where they landed before, on their way to setting one up" do
    newcomer = create(:user, :with_zero_workspaces, password: "SecureP@ssw0rd123!")

    post session_path, params: { email_address: newcomer.email_address, password: "SecureP@ssw0rd123!" }

    expect(response).to redirect_to(root_path)
  end

  it "returns someone who followed a link to where they were going" do
    community = lakeside
    member = member_in(community)
    get workspace_path(community)
    expect(response).to redirect_to(new_session_path)

    post session_path, params: { email_address: member.email_address, password: "SecureP@ssw0rd123!" }

    expect(response).to redirect_to(workspace_path(community))
  end
end
