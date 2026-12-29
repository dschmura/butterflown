require "rails_helper"

# Which settings links each role sees on the members page, the one settings page every role but a guest can
# open. The browser side is spec/system/settings/org_context_spec.rb (#151).
RSpec.describe "Settings sidebar visibility (workspace context)", type: :request do
  include_context "settings sidebar items"

  def org_sidebar
    Capybara.string(response.body)
            .find("nav[aria-label='#{I18n.t("settings.sidebar.strip_heading.workspace")}']")
  end

  def sign_in_and_load(*traits)
    workspace = create(:workspace, name: "Acme Corp")
    user = create(:user)
    create(:membership, *traits, user: user, workspace: workspace)
    sign_in(user)
    get workspace_members_path(workspace)
  end

  context "as an Owner" do
    it "shows all three org items" do
      sign_in_and_load(:owner)

      expect(org_sidebar).to have_link(item("profile"))
      expect(org_sidebar).to have_link(item("members"))
      expect(org_sidebar).to have_link(item("limits_and_plan"))
    end
  end

  # The Profile + Limits & Plan gates consult Workspaces::ProfilePolicy /
  # Workspaces::SettingsPolicy (manage_settings), not the default WorkspacePolicy
  # (manage_workspace) — so an Admin, who lacks manage_workspace, still sees them.
  context "as an Admin (manage_settings without manage_workspace)" do
    it "shows all three org items" do
      sign_in_and_load(:admin)

      expect(org_sidebar).to have_link(item("profile"))
      expect(org_sidebar).to have_link(item("members"))
      expect(org_sidebar).to have_link(item("limits_and_plan"))
    end
  end

  context "as a Member (no manage_settings)" do
    it "shows the items gated only on membership" do
      sign_in_and_load

      expect(org_sidebar).to have_link(item("members"))
    end

    it "hides the manage_settings-gated items" do
      sign_in_and_load

      expect(org_sidebar).to have_no_link(item("profile"))
      expect(org_sidebar).to have_no_link(item("limits_and_plan"))
    end
  end

  it "never renders personal-context items in the org sidebar" do
    sign_in_and_load(:owner)

    expect(org_sidebar).to have_no_link(item("notifications"))
    expect(org_sidebar).to have_no_link(item("security"))
    expect(org_sidebar).to have_no_link(item("appearance"))
  end
end
