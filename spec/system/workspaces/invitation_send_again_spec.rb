require "rails_helper"

RSpec.describe "Sending an invitation again from the invite form", type: :system do
  it "asks before inviting someone already invited, then sends to both" do
    owner = create(:membership, :owner)
    workspace = owner.workspace
    create(:invitation, invitable: workspace, email: "invited@example.com", invited_by: owner.user)
    sign_in_via_cookie(owner.user)

    visit new_workspace_invitation_path(workspace)
    fill_in I18n.t("workspaces.invitations.new.emails_label"), with: "invited@example.com\nnew@example.com"
    click_button I18n.t("workspaces.invitations.new.submit")

    expect(page).to have_css("[data-slot='already-invited']", focused: true)
    expect(axe_clean_in_both_themes?(axe_options)).to be(true),
      "AAA violations on the confirm step: #{axe_violations_in_both_themes(axe_options).join("\n")}"

    click_button I18n.t("workspaces.invitations.confirm.include", count: 1)

    expect(page).to have_no_css("[data-slot='already-invited']")
    expect(page).to have_text("2 invitations sent.")
  end
end
