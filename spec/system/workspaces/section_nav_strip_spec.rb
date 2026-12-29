require "rails_helper"

RSpec.describe "Workspace settings section-nav strip (mobile)", type: :system do
  it "shows the settings' sections as an in-page strip with the current one marked, and no tabs at the foot" do
    user = create(:user)
    workspace = create(:workspace, personal: false)
    create(:membership, :owner, user: user, workspace: workspace)
    sign_in_via_cookie(user)
    cdp_resize(375, 667)

    visit workspace_members_path(workspace)

    expect(page).to have_css("nav[aria-labelledby='section-nav-strip-heading'] a[aria-current='page']",
                             text: I18n.t("settings.sidebar.items.members"))
    expect(page).to have_no_css("[data-community-tabs]")
  end
end
