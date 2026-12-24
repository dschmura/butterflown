require "rails_helper"

RSpec.describe "A member's dialog while the page refreshes itself", type: :system do
  it "stays open when a colleague joins, still closes, and leaves the page usable" do
    workspace = create(:workspace)
    sign_in_new_owner_of(workspace)
    colleague = create(:membership, workspace: workspace)
    open_subscribed_page workspace_members_path(workspace)
    click_button I18n.t("workspaces.members.index.deactivate_aria", name: colleague.user.full_name)
    expect(page).to have_css("dialog:modal", text: colleague.user.full_name)

    joined = create(:membership, workspace: workspace)
    expect(page).to have_css("tr", text: joined.user.full_name, visible: :all, wait: 15)

    expect(page).to have_css("dialog:modal", text: colleague.user.full_name)
    click_button I18n.t("modals.cancel")
    expect(page).to have_no_css("dialog:modal", visible: :all)
    find("#user-menu-button").click
    expect(page).to have_css("#user-menu[role=menu]")
  end
end
