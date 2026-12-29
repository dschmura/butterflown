require "rails_helper"

RSpec.describe "Settings hub — demotion while viewing", type: :system do
  # Members moved off the settings layout into the workspace shell (nav IA
  # refactor Task 3); the equivalent of the old settings-hub <aside> for this
  # page is the shell's secondary sub-nav (_workspace_settings_subnav).
  def sidebar_selector
    "nav[aria-label='#{I18n.t("settings.sidebar.strip_heading.workspace")}']"
  end

  # Demoted to member, not guest: a member keeps this page, so the refresh stays on it and loses only the
  # link that needs manage_settings.
  it "re-renders the sidebar via Turbo morph when the user's role is changed in another tab" do
    workspace = create(:workspace, name: "Acme Corp")
    create(:membership, :owner, user: create(:user), workspace: workspace)
    member = create(:user)
    member_membership = create(:membership, :admin, user: member, workspace: workspace)
    member_role = Role.system_default!("member")
    sign_in_via_cookie(member)
    visit workspace_members_path(workspace)

    within(sidebar_selector) do
      expect(page).to have_link(I18n.t("settings.sidebar.items.limits_and_plan"))
    end

    # The role change must wait for the workspace stream too, not just notifications, or the refresh is lost.
    expect(page).to have_css("turbo-cable-stream-source", visible: :all, count: 2)
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)

    # Simulate the "other tab" admin demoting this user. The after_update_commit
    # broadcast on Membership fires broadcast_refresh_to workspace, which the
    # current tab's turbo_stream_from picks up and morphs in.
    member_membership.update!(role: member_role)

    # Wait for the broadcast to LAND, not for a duration: the morph re-renders
    # this member's own role cell, so the new role name appearing there is the
    # observable that the whole round trip (commit → Solid Cable → WebSocket →
    # morph) completed. wait: 15 because a 5s budget lost to that trip under
    # the 18-worker pre-push suite (#841) — an absence assertion alone cannot
    # distinguish "morph pending" from "gating broken".
    within("##{ActionView::RecordIdentifier.dom_id(member_membership, :role)}") do
      expect(page).to have_text(member_role.name, wait: 15)
    end

    # Morph landed; the demoted link's absence needs no budget of its own.
    within(sidebar_selector) do
      expect(page).not_to have_link(I18n.t("settings.sidebar.items.limits_and_plan"))
    end
  end
end
