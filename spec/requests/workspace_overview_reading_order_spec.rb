require "rails_helper"

# On a phone the workspace's name comes before the settings' strip of sections: identity before navigation.
RSpec.describe "Workspace settings reading order", type: :request do
  it "renders the workspace name heading before the section-nav strip" do
    workspace = create(:workspace)
    sign_in_as_owner_of(workspace)

    get edit_workspace_path(workspace)

    body = response.body
    name_pos = body.index("workspace-name-heading")
    strip_pos = body.index("section-nav-strip-heading")
    expect(name_pos).to be_present
    expect(strip_pos).to be_present
    expect(name_pos).to be < strip_pos
  end
end
